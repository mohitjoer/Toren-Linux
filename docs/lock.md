# The lock screen

hyprlock locks the session. That is a decision, not a fallback: it is mature, it
is in the Void archive, and it runs as a process of its own, apart from the
shell. The shell, hypridle and the `toren-shell` daemon only decide when it
runs.

| Piece           | Where                                                             | Job                                                                            |
| --------------- | ----------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| hyprlock        | `session/hyprland/hyprlock.conf`                                  | the look: blurred wallpaper, clock, date, password field, battery              |
| hypridle        | `session/hyprland/hypridle.conf`                                  | dim, an ungated screensaver, lock, screen off, and locking before sleep        |
| `toren-idle`    | `session/toren-idle`, `system/runit/user-services/toren-idle/run` | runs hypridle with the timeouts                                                |
| the desktop     | `shell-desktop/scripts/colors/switchwall.sh`                      | keeps the lock's wallpaper link current                                        |
| Lockscreen page | `shell/hub/pages/LockscreenPage.qml`                              | says what is missing; locks now                                                |

## Timeouts

`org.toren.desktop` holds `idle-dim-seconds`, `idle-blank-seconds` and
`idle-lock-seconds`; 0 means never. hypridle cannot read GSettings, so
`toren-idle start` reads them with `gsettings` and exports `ASURA_IDLE_DIM`,
`ASURA_IDLE_BLANK` and `ASURA_IDLE_LOCK`, leaving a variable unset for a 0.
`hypridle.conf` wraps the dim, lock and screen-off listeners in `# hyprlang if VAR`,
so an unset variable drops that stage. A fourth listener is not gated: at 300
seconds it runs `toren-cmd-screensaver`. There is no generated file.

`toren config set` asks a running shell for `reloadSettings`
(`desktop/cmd/toren/config.go`). On the default desktop that function is empty
(`shell-desktop/toren/TorenBridge.qml`), and nothing in the tree calls
`toren-idle apply` after a write. `apply` restarts idle only when the three
timeouts differ from the ones it started with. If `systemctl` is on `PATH` it
runs `systemctl --user try-restart toren-idle.service`; otherwise, when
`~/.config/service/toren-idle` exists, it runs `sv restart` on that service;
otherwise it `pkill`s `hypridle`.
A change made by hand or in the Hub takes effect at the next `toren-idle apply`,
service restart, or login.

## One clock

hypridle is the only idle clock. It respects D-Bus and elogind inhibitors (a
browser playing a video, Keep Awake) as well as Wayland ones. The dim stage does
not touch the backlight: it writes `dim` to `$XDG_RUNTIME_DIR/toren-idle`, and
`awake` on activity clears it. Nothing in the current desktop reads that file.
The screen-off stage is `hyprctl dispatch 'hl.dsp.dpms({ action = "off" })'`,
and resume turns DPMS back on, so there is no blank scrim.

## The lock command

`toren-shell lock` is the client of the `toren-shell` daemon
(`desktop/cmd/toren-shell/main.go` forwards every ordinary verb over the socket;
`desktop/cmd/toren-shell/actions.go` starts hyprlock). Super+L, hypridle's lock
stage, and hypridle's `before_sleep_cmd` all run that command. The client
fails if the daemon is not reachable. When the daemon handles it:

1. it returns success and starts nothing when this user's hyprlock is already running;
2. it runs `hyprlock -c CONF`, with CONF the first path that exists of
   `~/.config/toren/hyprland/hyprlock.conf` and
   `/usr/share/toren/hyprland/hyprlock.conf`, or plain `hyprlock` when neither exists;
3. it fails with an error that names hyprlock when hyprlock is not installed.

`loginctl lock-session` is not wired to this command. The default desktop's
Lock button runs `toren-shell lock` and falls back to `loginctl lock-session`
only if that fails (`shell-desktop/modules/common/functions/Session.qml`).
The daemon's own sleep path also locks before suspend
(`desktop/cmd/toren-shell/sleepwake.go`).

## Choices and limits

- `hypridle` 0.1.7 aborts when given `-c` unless a config also exists on its
  default search path (fixed in 0.1.8). `toren-idle` puts a link to the real one
  on `XDG_CONFIG_DIRS` for it.
- `inhibit_sleep = 3` makes the machine wait for the lock before it suspends. If
  hyprlock never starts, logind suspends after its delay anyway.
- hyprlock's own fingerprint support is left off (`hyprlock.conf` has no
  fingerprint block). `toren enable fingerprint` installs `fprintd` and adds
  `pam_fprintd.so` to `/etc/pam.d/hyprlock` (`desktop/cmd/toren/fingerprint.go`,
  `fprintd` in `system/packages-void.yaml`). Turning on hyprlock's own reader
  as well would ask twice.
- The lock background is a link at `~/.config/toren/current/background`.
  `shell-desktop/scripts/colors/switchwall.sh` points it at the wallpaper,
  including a video. hyprlock cannot draw a video, so a video path falls back
  to the solid colour in `hyprlock.conf`.
- **The dim stage draws nothing under the default desktop.** hypridle still
  writes `dim` to `$XDG_RUNTIME_DIR/toren-idle` on time, but the only reader was
  Toren's own shell (`shell/Idle.qml`, removed in `acca0f6`), so the
  *Dim after* setting has no visible effect until the desktop reads that file.
  Locking and blanking are unaffected.
- There is no suspend stage: `org.toren.desktop` has no key for it. Adding
  `idle-suspend-seconds` (schema and registry page) and one more `# hyprlang if`
  block in `hypridle.conf` that runs `toren-shell suspend` is all it takes.
- **Ctrl+Alt+Delete** opens the session screen
  (`shell-desktop/modules/ii/sessionScreen/SessionScreen.qml` when
  `panelFamily` is `ii`, the default). It offers Lock, Sleep, Logout, Shutdown,
  Reboot, and Firmware. Sleep runs `loginctl suspend`, then `systemctl suspend`
  if that fails. `Session.hibernate()` is implemented in
  `shell-desktop/modules/common/functions/Session.qml` and is not a button on
  that screen.
