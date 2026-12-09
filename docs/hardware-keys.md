# Hardware keys

Brightness, the keyboard backlight and the touchpad key work for the person at the
machine without joining any group. This is what each one does, and the facts about
the ASUS TUF Gaming F15 (FX507ZC4) they were checked against.

## Brightness and the keyboard backlight

`/sys/class/backlight/*/brightness` is group `video` and mode `0664`. `toren brightness`
writes through `DefaultChain` in `desktop/internal/backlight/set.go`, and stops at the
first route that succeeds:

1. **logind**: `org.freedesktop.login1.Session.SetBrightness(subsystem, name, value)`. On Void that bus name is `elogind`. The session owner needs no extra group.
2. **`brightnessctl`**: `brightnessctl -q -c CLASS -d NAME set RAW`, when the binary is installed. It is skipped for a DDC/CI monitor.
3. **Direct sysfs write**: only when this user can write the brightness file.
4. **`ddcutil` (DDC/CI monitors only)**: an external monitor has no sysfs brightness file. `toren brightness` finds it with `ddcutil detect --brief` and writes VCP 10 with `ddcutil -b N setvcp 10 VALUE --noverify`. A read is `ddcutil -b N getvcp 10 --brief`. The other three routes refuse a DDC device, and `ddcutil` refuses a sysfs backlight.

`toren-sysd` (`/run/toren/sysd.sock`, runit service `/etc/sv/toren-sysd`) is the fallback for `toren power profile`, not for backlight writes. It does not touch `/sys/class/backlight`.

`toren brightness list` prints which route each device has, including external
monitors.

| Entry point                                          | Does                                                          |
| ---------------------------------------------------- | ------------------------------------------------------------- |
| `toren-cmd-brightness +5`, `-5`, `40%`               | what the keys, the daemon and the sliders call                |
| `toren brightness up\|down\|set\|get [--device kbd]` | the same, with the keyboard backlight (whole levels)          |
| `toren brightness ... --device external\|ddc-N\|NAME` | controls a DDC/CI monitor (see below)                        |
| `toren-hw-backlight`                                 | prints the screen's backlight, for readers that need the name |

Steps are five points of _perceived_ brightness (a cube-root curve, `Gamma` 3 in
`desktop/internal/backlight/backlight.go`), about seventeen presses from full to the
floor, and a screen never goes below 1%. A held key is
serialised so presses are not lost. The screen is the backlight whose connector is a
connected internal panel (eDP, LVDS, DSI); a name list is the fallback when the DRM
tree cannot say.

## External monitors (DDC/CI)

`toren brightness list` shows external monitors beside the laptop panel when
`/sys/class/drm` reports a connected non-internal connector and `ddcutil` is
installed. Each entry is named `ddc-<i2c-bus>` and labelled with its DRM
connector, for example `ddc-7 (DP-2)`.

```sh
toren brightness list
toren brightness get --device ddc-7
toren brightness set 40 --device ddc-7
toren brightness up --device DP-2
```

A monitor can be named by its `ddc-N` name, its connector (`DP-2` or
`card1-DP-2`), its i2c bus number, or the word `external` (the first monitor).
A value with no sign is a level and a signed value is a step, exactly as for the
panel. The current level comes from `ddcutil -b N getvcp 10 --brief`; a write
is `ddcutil -b N setvcp 10 VALUE --noverify`.

Probing is the expensive part: `ddcutil detect` walks every i2c bus (11.5s
measured on a hybrid laptop), so it runs only when `toren brightness list` asks
for it or a DDC device is named, and only after sysfs says an external connector
is attached. The media keys still target the internal panel. On a machine with
no internal backlight (a desktop), the default panel falls back to the first
external monitor, so the keys are not dead.

`ddcutil` is optional. It is listed in `system/packages-void.yaml` and the
optional test set. If it is missing, `toren brightness list` still prints the
internal devices and says on stderr why the external entries are absent, and
`--device external` reports the missing tool instead of failing silently. The
sidebar's external-monitor faders use `ddcutil` directly
(`shell/Services/Devices.qml`); this CLI route makes the same monitor reachable
from the keys and scripts.

## Touchpad

`toren-touchpad on|off|toggle|status|restore` (`system/helpers/input/toren-touchpad`)
runs `hyprctl -r keyword device[NAME]:enabled` for every pointer in `hyprctl devices -j`
whose name contains `touchpad`. Hyprland cannot say whether a device is enabled and
enables every pad again when it rereads its config, so the intent is the flag file
`$XDG_RUNTIME_DIR/toren/touchpad-off` (or `/tmp/toren/touchpad-off` when the runtime
directory is unset). `session/hyprland/input.conf` runs `toren-touchpad restore` when
the config loads. Nothing outlives the session.

## This machine

|                  |                                                                                                                                                                                                    |
| ---------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Screen           | `intel_backlight`, raw, 0..96000, on `card1-eDP-1`; `root:video 0664`                                                                                                                              |
| Keyboard         | `asus::kbd_backlight`, 0..3. The kernel default is `root:input`. The TUF model quirk installs `/etc/udev/rules.d/90-asus-backlight.rules`, which runs `chmod a+w` on that brightness file (`system/hardware/models/asus-tuf-fx507zc4.yaml`) |
| Touchpad         | `asup1205:00-093a:2003-touchpad`                                                                                                                                                                   |
| Keys             | `Asus WMI hotkeys` advertises `KEY_BRIGHTNESSUP/DOWN`, `KEY_KBDILLUMUP/DOWN`, `KEY_TOUCHPAD_TOGGLE/ON`. The ASUS driver steps the keyboard LED itself, so the two `XF86Kbd*` binds do nothing here |
| Platform profile | `balanced` of `quiet balanced performance`, root-writable. `toren-sysd` writes it; `toren power profile` is the command. `tlp` is installed with governor, EPP, and platform profile left to `toren-sysd` (`system/packages-void.yaml`, `system/udev/70-pwm-fan.rules`) |
| Battery          | `BAT0` and `BAT1` both receive `charge_control_end_threshold` 80 from `system/udev/99-battery-threshold.rules`. A saved user limit is reapplied by `toren-charge-limit-apply`                                                                                              |

## Charge limit

`toren power threshold [percentage]` (`desktop/cmd/toren/power.go`) accepts 20–100,
writes that end threshold to whichever of these nodes exists, and stores the number
in `/etc/toren/charge-limit`:

- `/sys/class/power_supply/BAT0/charge_control_end_threshold` and the `BAT1` twin
- `charge_stop_threshold` on the same batteries
- `/sys/devices/platform/lg-laptop/battery_care_limit`
- Lenovo `conservation_mode` (on above 90 percent it is cleared, otherwise set)

`toren power threshold reset` deletes `/etc/toren/charge-limit`.
`system/udev/99-battery-threshold.rules` writes `80` to `charge_control_end_threshold`
on `BAT0` and `BAT1`. `system/udev/99-toren-charge-limit.rules` then runs
`/usr/bin/toren-charge-limit-apply`, which reapplies `/etc/toren/charge-limit` to the
end and stop threshold files when that file exists. There is no
`battery-charge-limit` runit service; persistence is the udev rule plus that file.
