# Hardware keys

Brightness, the keyboard backlight and the touchpad key work for the person at the
machine without joining any group. This is what each one does, and the facts about
the ASUS TUF Gaming F15 (FX507ZC4) they were checked against.

## Brightness and the keyboard backlight

`/sys/class/backlight/*/brightness` is group `video` and mode `0664`. Toren does not
rely on `elogind`/`logind` for brightness control. Instead, `toren brightness` makes
a multi-tiered attempt:

1. **`elogind` (if active)**: `org.freedesktop.login1.Session.SetBrightness(subsystem, name, value)` writes the value as root for the owner of the active session.
2. **`brightnessctl`**: Falls back to `brightnessctl` if available.
3. **Direct sysfs write**: If the sysfs file is writable by the user.
4. **`toren-sysd` fallback**: Falls back seamlessly to `toren-sysd` via `/run/toren/sysd.sock`. `toren-sysd` runs as root under runit and writes to the appropriate `/sys/class/backlight/<device>/brightness` file on behalf of the user session.
5. **`ddcutil` (external monitors only)**: An external monitor has no sysfs
   brightness file. `toren brightness` finds it with `ddcutil detect --brief`
   and writes VCP 10 with `ddcutil --bus N setvcp 10 VALUE --noverify`. This is
   a separate backend, not a fallback for a sysfs backlight: it is only tried
   for a DDC/CI device.

`toren brightness list` prints which route each device has, including external
monitors.

| Entry point                                          | Does                                                          |
| ---------------------------------------------------- | ------------------------------------------------------------- |
| `toren-cmd-brightness +5`, `-5`, `40%`               | what the keys, the daemon and the sliders call                |
| `toren brightness up\|down\|set\|get [--device kbd]` | the same, with the keyboard backlight (whole levels)          |
| `toren brightness ... --device external\|ddc-N\|NAME` | controls a DDC/CI monitor (see below)                        |
| `toren-hw-backlight`                                 | prints the screen's backlight, for readers that need the name |

Steps are five points of _perceived_ brightness (a cube-root curve), about sixteen
presses from full to the floor, and a screen never goes below 1%. A held key is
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
panel. The current level comes from `ddcutil --bus N getvcp 10 --brief`; a write
is `ddcutil --bus N setvcp 10 VALUE --noverify`.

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

`toren-touchpad on|off|toggle|status|restore` runs `hyprctl -r keyword
device[NAME]:enabled` for every pointer device whose name ends in `touchpad`.
Hyprland cannot say whether a device is enabled and enables every pad again when it
rereads its config, so the intent is a flag file under `$XDG_RUNTIME_DIR` and the
conf runs `toren-touchpad restore` on each reload. Nothing outlives the session.

## This machine

|                  |                                                                                                                                                                                                    |
| ---------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Screen           | `intel_backlight`, raw, 0..96000, on `card1-eDP-1`; `root:video 0664`                                                                                                                              |
| Keyboard         | `asus::kbd_backlight`, 0..3. World-writable only because of the user's own `/etc/udev/rules.d/99-asus-tuf.rules`; the default is `root:input`                                                      |
| Touchpad         | `asup1205:00-093a:2003-touchpad`                                                                                                                                                                   |
| Keys             | `Asus WMI hotkeys` advertises `KEY_BRIGHTNESSUP/DOWN`, `KEY_KBDILLUMUP/DOWN`, `KEY_TOUCHPAD_TOGGLE/ON`. The ASUS driver steps the keyboard LED itself, so the two `XF86Kbd*` binds do nothing here |
| Platform profile | `balanced` of `quiet balanced performance`, root-writable; power-profiles-daemon owns it                                                                                                           |
| Battery          | `BAT1` (the user's `99-asus-tuf.rules` says `BAT0`), `charge_control_end_threshold` 80, root-writable                                                                                              |

## Charge limit

Not handled by code. The threshold is `root` only, and UPower's passwordless route
(`org.freedesktop.UPower.enable-charging-limit`) is unavailable because it needs a
start threshold and ASUS has only an end one (`ChargeThresholdSupported` is false).
On this machine the limit is already 80 and survives reboots through the user's own
`battery-charge-limit.service`, which writes `BAT1` at boot. Changing it is
`echo 70 | sudo tee /sys/class/power_supply/BAT1/charge_control_end_threshold`, plus
the same edit in the unit. A change from the Hub without a password would need a
`pkexec` helper and a polkit rule pinned to its path; that is not ported.
