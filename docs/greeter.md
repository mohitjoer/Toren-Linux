# The login screen

Toren's login screen is an SDDM theme, `session/sddm/themes/toren`. SDDM runs it
inside the kiosk Weston that `session/toren-greeter` starts (`shell=kiosk-shell.so`).
The theme logs in through SDDM's own API (`sddm.login`), so PAM does the
authenticating exactly as it does for any SDDM theme and Toren touches nothing
under `/etc/pam.d`.

The clock (`HH:mm`) and the date sit at the top center. A bar at the top right
shows the battery, when `/sys` can be read, and Sleep, Restart and Shut down
when the daemon allows them (`sddm.canSuspend`, `sddm.canReboot`,
`sddm.canPowerOff`). Those power controls, and each profile and session row,
are the chips in `session/sddm/themes/toren/Chip.qml`. The center is the
selected account: a round avatar (the account image, or the first letter of
the name), the name, and a password pill. The account is the one SDDM remembers
(`userModel.lastUser`), or the first account when there is no remembered user.
A Settings gear at the bottom right opens Profiles and Desktop. Profiles lists
the accounts SDDM already exposes; Desktop lists sessions, with the
`toren.desktop` session first and preselected. The background is
`/usr/share/toren/backgrounds/eva-berserk.jpg`.

The battery percentage comes from `/sys/class/power_supply` (the first of
`BAT0`, `BAT1`, `BAT2`, `BATT`, `CMB0`, and `battery` that has a capacity).
Qt refuses that `file://` read unless `QML_XHR_ALLOW_FILE_READ=1`.
`session/sddm/toren.conf` sets that as `GreeterEnvironment`. A refused read, or
no battery, leaves the indicator hidden. A status of `charging` draws a bolt
beside the percentage.

`session/toren-greeter` is the `CompositorCommand` in that same drop-in. The
image's `/etc/environment` sets `LIBSEAT_BACKEND=seatd`, and SDDM runs the
script as the unprivileged sddm user. If `LIBSEAT_BACKEND` is unset or `seatd`,
`/run/seatd.sock` is not writable, and elogind is running or `/run/elogind` or
`/run/systemd/seats` exists, the script sets `LIBSEAT_BACKEND=logind` so Weston
can open the display. If `LIBGL_ALWAYS_SOFTWARE` is unset and the machine is a
VirtualBox, VMware, QEMU, or KVM guest, the script sets
`LIBGL_ALWAYS_SOFTWARE=1`. When `/etc/default/keyboard` names a layout, the
script writes it into the Weston config it generates.

## Turning it on

The package ships the SDDM settings as `/usr/share/toren/session/sddm/toren.conf`
and leaves `/etc` alone. Installing the package does not change the login screen.

`installation/toren-installer.sh` copies that file to
`/etc/sddm.conf.d/10-toren.conf` when the packaged config,
`/usr/bin/sddm-greeter-qt6`, `/usr/bin/weston`, and `/etc/sv/sddm` are all
present. On an unencrypted install it also links `/etc/sv/sddm` to
`/etc/runit/runsvdir/default/sddm`, so SDDM comes up at boot. An encrypted
install receives the same drop-in and does not link the service: after the
LUKS passphrase, tty1 auto-logs in and `/etc/profile.d/toren-autologin.sh`
starts `/usr/share/toren/session/toren-session`.

On a machine where that copy has not been made:

1. `sudo xbps-install -S sddm weston`. Keep the current display manager until the
   later steps have worked.
2. `toren greeter test` draws the screen inside your session for a minute, with
   logging in switched off. Esc leaves.
3. `toren greeter enable` checks that everything is installed and prints the
   `sudo install` command that copies the file to `/etc/sddm.conf.d/10-toren.conf`.
4. Link and start the sddm runit service, then reboot. The link is what enables
   a runit service:

   `sudo ln -sf /etc/sv/sddm /etc/runit/runsvdir/default/sddm && sudo sv start sddm`

`toren greeter disable` prints the command that removes
`/etc/sddm.conf.d/10-toren.conf`. Removing that file leaves the service link in
place.

## If the login screen is broken

Switch to a text console with Ctrl+Alt+F3, log in, and run
`sudo rm /etc/sddm.conf.d/10-toren.conf`. SDDM's own default is an X11 greeter.
`system/packages-void.yaml` includes `xorg-server-xwayland` and does not include
the Xorg display server that greeter needs, so if SDDM still does not come up,
stop the sddm runit service (`sudo sv stop sddm`) and start whichever display
manager you had.

To find out why: `journalctl -u sddm`. The helper at `system/helpers/journalctl`
reads `/var/log/sddm/current` and ignores `-b`. "Fallback to embedded theme"
followed by a QML error means the theme did not load; "Wayland socket watcher
timed out" means Weston did not start.

## What has not been run

The theme has been driven with mock SDDM objects under `qmltestrunner` and
rendered offscreen (`session/sddm/theme_test.qml`, from `session/greeter_test.sh`).
It has not been run inside `sddm-greeter-qt6` under Weston. Check first that
`toren greeter test` shows the screen, then that a real login works from the
greeter, then a second monitor: every screen shows the form, and keyboard focus
lands on whichever Weston activates.

## Left out on purpose

No blur and no keyboard-layout indicator, and no field for an account SDDM
hides. The password field uses the keymap `toren-greeter` copied from
`/etc/default/keyboard`. SDDM's keyboard model is empty under Wayland, so a
layout indicator would have to be guessed from key events. A Caps Lock notice
appears in the line under the password only when PAM sends one through SDDM.
SDDM's remembered last session is ignored: Toren stays preselected until a
Desktop row in the Settings menu picks another.
