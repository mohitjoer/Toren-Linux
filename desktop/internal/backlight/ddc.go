package backlight

import (
	"context"
	"errors"
	"fmt"
	"os/exec"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"
)

// A DDC/CI monitor is not a sysfs backlight: it answers over i2c. ddcutil is
// the tool that walks the buses and speaks VCP to it. The timeouts are the
// measured costs: detect walks every i2c bus (11.5s on a hybrid laptop),
// while a single getvcp/setvcp is fast.
const (
	ddcDetectTimeout = 15 * time.Second
	ddcQueryTimeout  = 3 * time.Second
	ddcSetTimeout    = 4 * time.Second
)

// DdcRunner runs ddcutil and returns its combined output. A test injects one;
// the zero value reaches the real binary on PATH.
type DdcRunner func(ctx context.Context, args ...string) ([]byte, error)

// Ddc discovers and controls external monitors over DDC/CI. It also implements
// Writer, so it can sit in a normal brightness Chain beside the sysfs routes.
type Ddc struct {
	Run DdcRunner
}

func (Ddc) Name() string { return "ddcutil" }

func (d Ddc) run(ctx context.Context, timeout time.Duration, args ...string) ([]byte, error) {
	if d.Run != nil {
		return d.Run(ctx, args...)
	}
	bin, err := exec.LookPath("ddcutil")
	if err != nil {
		return nil, fmt.Errorf("%w: ddcutil is not installed", ErrUnavailable)
	}
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	out, err := exec.CommandContext(ctx, bin, args...).CombinedOutput()
	if err != nil {
		msg := strings.TrimSpace(string(out))
		if msg == "" {
			msg = err.Error()
		}
		return out, errors.New(msg)
	}
	return out, nil
}

// DdcMonitor is one display ddcutil found.
type DdcMonitor struct {
	Bus       int
	Connector string // e.g. card1-DP-2, empty when ddcutil cannot name it
}

// Detect finds the external monitors ddcutil can talk to. The caller gates it
// on sysfs: a laptop with no external connector must not pay for the i2c walk.
func (d Ddc) Detect(ctx context.Context) ([]Device, error) {
	out, err := d.run(ctx, ddcDetectTimeout, "detect", "--brief")
	monitors := ParseDdcDetect(string(out))
	if len(monitors) == 0 {
		if err != nil {
			return nil, err
		}
		return nil, nil
	}

	devices := make([]Device, 0, len(monitors))
	seen := make(map[int]bool, len(monitors))
	for _, m := range monitors {
		if seen[m.Bus] {
			continue
		}
		seen[m.Bus] = true
		devices = append(devices, Device{
			Class: ClassDDC,
			Name:  fmt.Sprintf("ddc-%d", m.Bus),
			Kind:  KindExternal,
			Type:  "ddc",
			Bus:   m.Bus,
			Label: m.Connector,
			// ddcutil detect does not print the current brightness; Read fills
			// it in when a level is actually needed.
			Max:    100,
			Unread: true,
		})
	}
	sort.Slice(devices, func(i, j int) bool { return devices[i].Bus < devices[j].Bus })
	return devices, nil
}

// Read replaces a DDC device's guessed level with the monitor's real VCP 10
// value. A monitor that refuses is left Unread rather than reported as zero.
func (d Ddc) Read(ctx context.Context, device Device) (Device, error) {
	if device.Class != ClassDDC || device.Bus <= 0 {
		return device, fmt.Errorf("%w: not a DDC/CI monitor", ErrUnavailable)
	}
	out, err := d.run(ctx, ddcQueryTimeout, "-b", strconv.Itoa(device.Bus), "getvcp", "10", "--brief")
	if err != nil {
		return device, err
	}
	current, top, ok := ParseDdcBrightness(string(out))
	if !ok {
		return device, fmt.Errorf("ddcutil on bus %d did not report a brightness", device.Bus)
	}
	if top <= 0 {
		top = 100
	}
	device.Brightness = current
	device.Max = top
	device.Unread = false
	return device, nil
}

// Write sets VCP 10 on a DDC/CI monitor. --noverify is deliberate: the CLI
// reads the level itself when it needs one, and ddcutil's verification pass is
// slow enough to make a held brightness key feel dead.
func (d Ddc) Write(ctx context.Context, device Device, raw int) error {
	if device.Class != ClassDDC || device.Bus <= 0 {
		return fmt.Errorf("%w: ddcutil only writes a DDC/CI monitor", ErrUnavailable)
	}
	if raw < 0 {
		raw = 0
	}
	_, err := d.run(ctx, ddcSetTimeout,
		"-b", strconv.Itoa(device.Bus), "setvcp", "10", strconv.Itoa(raw), "--noverify")
	return err
}

var (
	ddcDisplay  = regexp.MustCompile(`^Display\s+\d+\s*$`)
	ddcBusLine  = regexp.MustCompile(`I2C bus:\s+/dev/i2c-(\d+)`)
	ddcConnLine = regexp.MustCompile(`DRM connector:\s+(\S+)`)
	ddcCard     = regexp.MustCompile(`^card\d+-`)
	ddcVCP10    = regexp.MustCompile(`(?m)^VCP\s+10\s+\S+\s+(\d+)\s+(\d+)`)
)

// ParseDdcDetect reads `ddcutil detect --brief`. Invalid-display blocks and the
// preamble are ignored: a monitor is only real when its block has an i2c bus.
func ParseDdcDetect(text string) []DdcMonitor {
	var (
		out []DdcMonitor
		cur *DdcMonitor
	)
	flush := func() {
		if cur != nil && cur.Bus > 0 {
			out = append(out, *cur)
		}
		cur = nil
	}
	for _, line := range strings.Split(text, "\n") {
		if ddcDisplay.MatchString(strings.TrimSpace(line)) {
			flush()
			cur = &DdcMonitor{}
			continue
		}
		if cur == nil {
			continue
		}
		if m := ddcBusLine.FindStringSubmatch(line); m != nil {
			if bus, err := strconv.Atoi(m[1]); err == nil {
				cur.Bus = bus
			}
		}
		if m := ddcConnLine.FindStringSubmatch(line); m != nil {
			cur.Connector = m[1]
		}
	}
	flush()
	return out
}

// ShortLabel is ddcutil's connector without its card prefix: card1-DP-2 -> DP-2.
func ShortLabel(connector string) string { return ddcCard.ReplaceAllString(connector, "") }

// ParseDdcBrightness reads a `ddcutil getvcp 10 --brief` line, VCP 10 C 50 100.
func ParseDdcBrightness(text string) (current, top int, ok bool) {
	m := ddcVCP10.FindStringSubmatch(text)
	if m == nil {
		return 0, 0, false
	}
	current, _ = strconv.Atoi(m[1])
	top, _ = strconv.Atoi(m[2])
	if top <= 0 {
		return 0, 0, false
	}
	return current, top, true
}
