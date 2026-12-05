package main

import (
	"bytes"
	"context"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	"toren/desktop/internal/backlight"
)

// fakeDdcutil stands in for the real ddcutil. It keeps one level per i2c bus
// and records the argv of every call, so a test can assert both the command
// line and the value that reached the monitor.
type fakeDdcutil struct {
	detect  string
	levels  map[int]int
	calls   []string
	failure error
}

func (f *fakeDdcutil) run(_ context.Context, args ...string) ([]byte, error) {
	f.calls = append(f.calls, strings.Join(args, " "))
	if f.failure != nil {
		return nil, f.failure
	}
	switch {
	case len(args) == 2 && args[0] == "detect" && args[1] == "--brief":
		return []byte(f.detect), nil
	case len(args) >= 4 && args[0] == "-b" && args[2] == "getvcp":
		bus, _ := strconv.Atoi(args[1])
		level, ok := f.levels[bus]
		if !ok {
			return nil, fmt.Errorf("no monitor on i2c-%d", bus)
		}
		return []byte(fmt.Sprintf("VCP 10 C %d 100\n", level)), nil
	case len(args) >= 6 && args[0] == "-b" && args[2] == "setvcp":
		bus, _ := strconv.Atoi(args[1])
		raw, _ := strconv.Atoi(args[4])
		f.levels[bus] = raw
		return nil, nil
	}
	return nil, fmt.Errorf("unexpected ddcutil arguments %v", args)
}

func (f *fakeDdcutil) called(fragment string) bool {
	for _, call := range f.calls {
		if strings.Contains(call, fragment) {
			return true
		}
	}
	return false
}

// A /sys with a screen at 10% of 1000 and a keyboard at level 2 of 3, written
// through the direct route the CLI falls back to when logind is not there.
func TestBrightnessCommand(t *testing.T) {
	root := t.TempDir()
	put := func(class, name, file, content string) {
		dir := filepath.Join(root, "class", class, name)
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, file), []byte(content+"\n"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	put("backlight", "intel_backlight", "brightness", "100")
	put("backlight", "intel_backlight", "max_brightness", "1000")
	put("leds", "asus::kbd_backlight", "brightness", "2")
	put("leds", "asus::kbd_backlight", "max_brightness", "3")

	var out, stderr bytes.Buffer
	env := brightnessEnv{
		Sys: backlight.Sysfs{Root: root}, Chain: backlight.Chain{backlight.Direct{}},
		Out: &out, Err: &stderr, State: t.TempDir(),
	}
	level := func(class, name string) int {
		raw, _ := os.ReadFile(filepath.Join(root, "class", class, name, "brightness"))
		n, _ := strconv.Atoi(strings.TrimSpace(string(raw)))
		return n
	}
	run := func(args ...string) int {
		out.Reset()
		return runBrightness(args, env)
	}
	screen := func() int { return level("backlight", "intel_backlight") }
	keys := func() int { return level("leds", "asus::kbd_backlight") }

	if code := run("set", "50"); code != exitOK || strings.TrimSpace(out.String()) != "50" || screen() != 500 {
		t.Fatalf("set 50: exit %d, printed %q, level %d", code, out.String(), screen())
	}
	// "-5" has to reach the parser as a value. As a flag it is a usage error and
	// the dim key does nothing.
	if code := run("set", "-5"); code != exitOK || screen() >= 500 {
		t.Fatalf("set -5: exit %d, level %d", code, screen())
	}
	dimmed := screen()
	if code := run("up"); code != exitOK || screen() <= dimmed {
		t.Fatalf("up: exit %d, %d -> %d", code, dimmed, screen())
	}

	// A keyboard steps whole levels, in either spelling of the flag.
	if code := run("down", "--device", "kbd"); code != exitOK || keys() != 1 {
		t.Fatalf("down kbd: exit %d, level %d", code, keys())
	}
	if code := run("up", "--device=kbd"); code != exitOK || keys() != 2 {
		t.Fatalf("up kbd: exit %d, level %d", code, keys())
	}

	if code := run("name"); code != exitOK || strings.TrimSpace(out.String()) != "intel_backlight" {
		t.Fatalf("name: exit %d, printed %q", code, out.String())
	}
	if code := run("get", "--device", "nope"); code != exitFail || !strings.Contains(stderr.String(), `no backlight named "nope"`) {
		t.Fatalf("unknown device: exit %d, stderr %q", code, stderr.String())
	}
	if code := run("set", "bright"); code != exitUsage {
		t.Fatalf("a word as a level: exit %d, want the usage code", code)
	}
}

// ddcFixture is a fake /sys with one internal panel and two external
// connectors, plus a ddcutil that answers for buses 7 and 8.
func ddcFixture(t *testing.T) (string, *fakeDdcutil, brightnessEnv) {
	t.Helper()
	root := t.TempDir()
	put := func(class, name, file, content string) {
		dir := filepath.Join(root, "class", class, name)
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, file), []byte(content+"\n"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	connector := func(name, status string) {
		put("drm", name, "status", status)
	}
	put("backlight", "intel_backlight", "brightness", "100")
	put("backlight", "intel_backlight", "max_brightness", "1000")
	connector("card1-eDP-1", "connected")
	connector("card1-DP-2", "connected")
	connector("card0-HDMI-A-1", "connected")

	fake := &fakeDdcutil{
		levels: map[int]int{7: 40, 8: 60},
		detect: `Display 1
   I2C bus:  /dev/i2c-7
   DRM connector:           card1-DP-2

Display 2
   I2C bus:  /dev/i2c-8
   DRM connector:           card0-HDMI-A-1
`,
	}
	ddc := backlight.Ddc{Run: fake.run}
	env := brightnessEnv{
		Sys:   backlight.Sysfs{Root: root},
		Chain: backlight.Chain{backlight.Direct{}, ddc},
		Ddc:   ddc,
		Out:   &bytes.Buffer{},
		Err:   &bytes.Buffer{},
		State: t.TempDir(),
	}
	return root, fake, env
}

func TestBrightnessDdcListAndControl(t *testing.T) {
	root, fake, env := ddcFixture(t)
	out := env.Out.(*bytes.Buffer)
	stderr := env.Err.(*bytes.Buffer)
	run := func(args ...string) int {
		out.Reset()
		stderr.Reset()
		return runBrightness(args, env)
	}

	if code := run("list"); code != exitOK {
		t.Fatalf("list: exit %d, stderr %q", code, stderr.String())
	}
	for _, want := range []string{
		"intel_backlight", "panel",
		"ddc-7 (DP-2)", "ddc-8 (HDMI-A-1)",
		"40%", "60%", "ddcutil",
	} {
		if !strings.Contains(out.String(), want) {
			t.Errorf("list lacks %q:\n%s", want, out.String())
		}
	}

	// The level can be reached by ddc-N, the connector, the full connector, the
	// bus number, or the "external" alias.
	for _, device := range []string{"ddc-7", "DP-2", "card1-DP-2", "7", "external"} {
		if code := run("get", "--device", device); code != exitOK || strings.TrimSpace(out.String()) != "40" {
			t.Fatalf("get %s: exit %d, printed %q, stderr %q", device, code, out.String(), stderr.String())
		}
	}
	if code := run("get", "--device", "8"); code != exitOK || strings.TrimSpace(out.String()) != "60" {
		t.Fatalf("get bus 8: exit %d, printed %q", code, out.String())
	}

	if code := run("set", "25", "--device", "DP-2"); code != exitOK || strings.TrimSpace(out.String()) != "25" {
		t.Fatalf("set 25: exit %d, printed %q, stderr %q", code, out.String(), stderr.String())
	}
	if fake.levels[7] != 25 || !fake.called("-b 7 setvcp 10 25 --noverify") {
		t.Fatalf("the write did not reach bus 7 as VCP 10 25: level %d, calls %v", fake.levels[7], fake.calls)
	}

	before := fake.levels[7]
	if code := run("set", "+5", "--device", "ddc-7"); code != exitOK {
		t.Fatalf("relative set: exit %d, stderr %q", code, stderr.String())
	}
	after, _ := strconv.Atoi(strings.TrimSpace(out.String()))
	if after <= before || fake.levels[7] <= before {
		t.Fatalf("relative set did not step up: printed %d, level %d, before %d", after, fake.levels[7], before)
	}

	// The internal panel still goes through sysfs, and the DDC fallback does not
	// interfere with it.
	if code := run("set", "50"); code != exitOK || strings.TrimSpace(out.String()) != "50" {
		t.Fatalf("internal set: exit %d, printed %q", code, out.String())
	}
	raw, _ := os.ReadFile(filepath.Join(root, "class", "backlight", "intel_backlight", "brightness"))
	if strings.TrimSpace(string(raw)) != "500" {
		t.Fatalf("internal brightness = %q, want 500", raw)
	}

	if code := run("get", "--device", "nope"); code != exitFail || !strings.Contains(stderr.String(), `no backlight named "nope"`) {
		t.Fatalf("unknown device: exit %d, stderr %q", code, stderr.String())
	}
}

func TestBrightnessDdcIsTheFallbackWhenThereIsNoPanel(t *testing.T) {
	root := t.TempDir()
	connector := filepath.Join(root, "class", "drm", "card1-DP-2")
	if err := os.MkdirAll(connector, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(connector, "status"), []byte("connected\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	fake := &fakeDdcutil{
		levels: map[int]int{7: 40},
		detect: "Display 1\n   I2C bus:  /dev/i2c-7\n   DRM connector:           card1-DP-2\n",
	}
	ddc := backlight.Ddc{Run: fake.run}
	var out, stderr bytes.Buffer
	env := brightnessEnv{
		Sys:   backlight.Sysfs{Root: root},
		Chain: backlight.Chain{backlight.Direct{}, ddc},
		Ddc:   ddc, Out: &out, Err: &stderr, State: t.TempDir(),
	}
	run := func(args ...string) int {
		out.Reset()
		stderr.Reset()
		return runBrightness(args, env)
	}

	if code := run("get"); code != exitOK || strings.TrimSpace(out.String()) != "40" {
		t.Fatalf("desktop fallback get: exit %d, printed %q, stderr %q", code, out.String(), stderr.String())
	}
	if code := run("set", "-5"); code != exitOK || fake.levels[7] >= 40 {
		t.Fatalf("desktop fallback set: exit %d, level %d", code, fake.levels[7])
	}
}

func TestBrightnessDdcWithoutTheToolStillListsThePanel(t *testing.T) {
	root := t.TempDir()
	put := func(class, name, file, content string) {
		dir := filepath.Join(root, "class", class, name)
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, file), []byte(content+"\n"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	put("backlight", "intel_backlight", "brightness", "100")
	put("backlight", "intel_backlight", "max_brightness", "1000")
	put("drm", "card1-DP-2", "status", "connected")

	fake := &fakeDdcutil{failure: fmt.Errorf("%w: ddcutil is not installed", backlight.ErrUnavailable)}
	ddc := backlight.Ddc{Run: fake.run}
	var out, stderr bytes.Buffer
	env := brightnessEnv{
		Sys: backlight.Sysfs{Root: root}, Chain: backlight.Chain{backlight.Direct{}},
		Ddc: ddc, Out: &out, Err: &stderr, State: t.TempDir(),
	}

	if code := runBrightness([]string{"list"}, env); code != exitOK {
		t.Fatalf("list: exit %d", code)
	}
	if !strings.Contains(out.String(), "intel_backlight") {
		t.Fatalf("list lost the internal panel without ddcutil: %q", out.String())
	}
	if !strings.Contains(stderr.String(), "ddcutil") {
		t.Fatalf("list did not say why the external entries were missing: %q", stderr.String())
	}

	out.Reset()
	stderr.Reset()
	if code := runBrightness([]string{"get", "--device", "external"}, env); code != exitFail {
		t.Fatalf("external without ddcutil: exit %d, want failure", code)
	}
	if !strings.Contains(stderr.String(), "ddcutil") {
		t.Fatalf("the failure did not name ddcutil: %q", stderr.String())
	}
}

func TestBrightnessDoesNotWalkI2cWithoutAnExternalConnector(t *testing.T) {
	root := t.TempDir()
	put := func(name, content string) {
		dir := filepath.Join(root, "class", "drm", name)
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, "status"), []byte(content+"\n"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	put("card1-eDP-1", "connected")

	fake := &fakeDdcutil{failure: fmt.Errorf("ddcutil was called without an external display")}
	ddc := backlight.Ddc{Run: fake.run}
	var out, stderr bytes.Buffer
	env := brightnessEnv{
		Sys: backlight.Sysfs{Root: root}, Chain: backlight.Chain{backlight.Direct{}},
		Ddc: ddc, Out: &out, Err: &stderr, State: t.TempDir(),
	}
	if code := runBrightness([]string{"list"}, env); code != exitOK {
		t.Fatalf("list: exit %d, stderr %q", code, stderr.String())
	}
	if len(fake.calls) != 0 {
		t.Fatalf("walked i2c with no external connector: %v", fake.calls)
	}
}
