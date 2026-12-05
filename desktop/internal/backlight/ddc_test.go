package backlight

import (
	"context"
	"errors"
	"reflect"
	"testing"
)

func TestParseDdcDetect(t *testing.T) {
	text := `Invalid display
   I2C bus:  /dev/i2c-2
   DRM connector:           card0-eDP-1

Display 1
   I2C bus:  /dev/i2c-7
   DRM connector:           card1-DP-2
   Monitor:                 DEL:U2720Q

Display 2
   I2C bus:  /dev/i2c-8
`
	want := []DdcMonitor{
		{Bus: 7, Connector: "card1-DP-2"},
		{Bus: 8},
	}
	if got := ParseDdcDetect(text); !reflect.DeepEqual(got, want) {
		t.Fatalf("monitors = %#v, want %#v", got, want)
	}
	if got := ParseDdcDetect("No displays found\n"); len(got) != 0 {
		t.Fatalf("a machine with no ddc displays reported %#v", got)
	}
}

func TestParseDdcBrightness(t *testing.T) {
	cases := []struct {
		in      string
		current int
		top     int
		ok      bool
	}{
		{"VCP 10 C 40 100\n", 40, 100, true},
		{"VCP 10 NC 0 100\n", 0, 100, true},
		{"VCP 10 C 35 100\n", 35, 100, true},
		{"VCP 60 C 50 100\n", 0, 0, false},
		{"VCP 10 C 40 0\n", 0, 0, false},
		{"", 0, 0, false},
	}
	for _, c := range cases {
		current, top, ok := ParseDdcBrightness(c.in)
		if current != c.current || top != c.top || ok != c.ok {
			t.Errorf("ParseDdcBrightness(%q) = %d, %d, %v; want %d, %d, %v",
				c.in, current, top, ok, c.current, c.top, c.ok)
		}
	}
}

func TestDdcDetectReadAndWriteUseTheBus(t *testing.T) {
	var calls [][]string
	run := func(_ context.Context, args ...string) ([]byte, error) {
		calls = append(calls, args)
		switch {
		case len(args) == 2 && args[0] == "detect":
			return []byte("Display 1\n   I2C bus:  /dev/i2c-7\n   DRM connector:           card1-DP-2\n"), nil
		case len(args) == 5 && args[0] == "-b" && args[2] == "getvcp":
			return []byte("VCP 10 C 35 100\n"), nil
		case len(args) == 6 && args[0] == "-b" && args[2] == "setvcp":
			return nil, nil
		}
		return nil, errors.New("unexpected ddcutil call")
	}
	ddc := Ddc{Run: run}
	ctx := context.Background()

	devices, err := ddc.Detect(ctx)
	if err != nil || len(devices) != 1 {
		t.Fatalf("Detect = %#v, %v", devices, err)
	}
	if d := devices[0]; d.Class != ClassDDC || d.Kind != KindExternal || d.Bus != 7 || d.Name != "ddc-7" || d.Label != "card1-DP-2" || !d.Unread {
		t.Fatalf("device = %+v", d)
	}
	if got := ShortLabel(devices[0].Label); got != "DP-2" {
		t.Fatalf("ShortLabel = %q, want DP-2", got)
	}

	fresh, err := ddc.Read(ctx, devices[0])
	if err != nil || fresh.Unread || fresh.Brightness != 35 || fresh.Max != 100 {
		t.Fatalf("Read = %+v, %v", fresh, err)
	}
	if err := ddc.Write(ctx, fresh, 55); err != nil {
		t.Fatal(err)
	}

	want := [][]string{
		{"detect", "--brief"},
		{"-b", "7", "getvcp", "10", "--brief"},
		{"-b", "7", "setvcp", "10", "55", "--noverify"},
	}
	if !reflect.DeepEqual(calls, want) {
		t.Fatalf("calls = %#v\nwant   %#v", calls, want)
	}
}

func TestDdcRefusesASysfsBacklight(t *testing.T) {
	if _, err := (Ddc{}).Read(context.Background(), f15); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("Read of a sysfs device = %v, want ErrUnavailable", err)
	}
	if err := (Ddc{}).Write(context.Background(), f15, 1); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("Write to a sysfs device = %v, want ErrUnavailable", err)
	}
}

func TestWritableByNamesDdcutilForAnExternalMonitor(t *testing.T) {
	external := Device{Class: ClassDDC, Name: "ddc-7", Kind: KindExternal, Bus: 7, Max: 100}
	ddc := Ddc{Run: func(context.Context, ...string) ([]byte, error) { return nil, nil }}

	if got := WritableBy(external, Chain{Logind{Dial: dialer(&fakeBus{})}, Brightnessctl{}, Direct{}, ddc}); got != "ddcutil" {
		t.Errorf("external route = %q, want ddcutil", got)
	}
	// The sysfs routes must not claim an external monitor, and ddcutil must not
	// claim the laptop panel.
	if got := WritableBy(f15, Chain{Logind{Dial: dialer(&fakeBus{})}, Direct{}, ddc}); got != "logind" {
		t.Errorf("internal route = %q, want logind", got)
	}
}
