# Welcome, pin and reload cover

Three small Quickshell windows that run beside the shell, each started by a wrapper in
`session/`. A configuration's root is the directory of its entry file, and the `qs.*`
imports resolve only from that root, so the entry files sit at the root of their tree:
`shell-desktop/welcome.qml`, `shell/pin.qml` and `shell/reload-cover.qml`.

| Window       | Started by                               | Compositor sees                                                                                          |
| ------------ | ---------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| Welcome tour | `toren-welcome [--if-first-run]`         | window titled `Welcome to Toren` (float + centre in `session/hyprland/window-rules.lua`)                 |
| Pinned shots | `toren-pin` (from `shell/shot.qml`)      | layer surface, namespace `toren-pin`, top layer                                                          |
| Reload cover | `toren-reload-cover begin\|finish\|fail` | layer surface, namespace `toren-reload-cover`, overlay layer                                             |

**Welcome.** `session/hyprland/autostart.lua` runs `/usr/bin/toren-welcome --if-first-run`
at login. On a live system (`/etc/toren-live`, or `boot=live` / `live` on the kernel
command line) that autostart starts `toren-installer-ui` and does not run the wrapper.
The wrapper's `--if-first-run` also exits before drawing on those same conditions.
Otherwise `--if-first-run` exits at once when
`${XDG_STATE_HOME:-$HOME/.local/state}/toren/welcome-done` (default
`~/.local/state/toren/welcome-done`) exists, removes any leftover
`toren-installer.desktop` from `~/Desktop` and `~/.local/share/applications`, and
the wrapper writes that marker file when the tour closes cleanly. Delete the file to see the
tour again, or run `toren-welcome`. `session/hyprland/hyprland.lua` loads
`window-rules.lua`, which floats and centres the literal title `Welcome to Toren`.
The same title rule is copied in `window-rules.conf`; the Lua config does not load that
file.

The tour is one file, `shell-desktop/welcome.qml`, drawn with the desktop's own widgets and
colours. Its look step writes the bar's edge and style through `Config`, and every other
button runs the command a shortcut or the launcher would. Super+F1 opens it again at any
time; `TOREN_WELCOME_STEP=3 toren-welcome` starts at a later step. The shortcuts are written
out in the file: `session/welcome_test.sh` checks them against
`session/hyprland/binds.lua`, and the Settings pages against `shell/hub/Hub.qml`.

**Pin.** `toren-shot` copies a PNG to `$XDG_RUNTIME_DIR/toren/pins/pin-*.png`, touches
`.poke` there and runs `toren-pin`, which holds the single-instance lock. Drag to move,
scroll to resize, middle-click or Esc to close; the host exits with the last pin.

**Reload cover.** `toren-reload-cover begin` raises the curtain and returns once every
output is covered, writing the token to `$XDG_RUNTIME_DIR/toren-reload-cover.json`.
The script's contract (`shell/scripts/toren-reload-cover`) expects `finish TOKEN`
or `fail TOKEN` once the reload completes. `desktop/cmd/toren-shell/src/daemon.rs`
(`Daemon::reload`) calls `reload_cover_begin()`, runs `restart_shell()`, and then
runs `toren-reload-cover finish TOKEN` or `fail TOKEN` itself. `shell-desktop/shell.qml`
does not call `finish`, and the old `shell/shell.qml` (`reloadHold`) was removed.
With no `finish` the cover shows failure after 16.5 s and opens (`shell/reload-cover.qml`). `shell/reload-cover/reload_cover_test.sh` runs the handshake against a
stand-in for Quickshell.
