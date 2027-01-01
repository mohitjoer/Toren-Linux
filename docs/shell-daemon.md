# The shell daemon

`toren-shell daemon` (runit service `torend`) is the process the shell's services talk to. It owns the
things QML should not do itself: the system tray host, NetworkManager, power profiles, the clipboard
history, weather, the night light, the key-press stream, the PolicyKit agent and the keyring prompter.
Every other `toren-shell <verb>` is a client that sends one line to it.

It was originally ported from another project's shell daemon. The command dispatch and socket
protocol are in `desktop/cmd/toren-shell/src/daemon.rs`; this page is how it runs here.

## Processes

```
runit user supervisor (~/.config/service)
  ├─ torend              /usr/bin/toren-shell daemon     socket $XDG_RUNTIME_DIR/toren-shell.sock
  └─ quickshell          quickshell -p <shell dir>
```

Turnstile, or [`session/runit/toren-user-services`](../session/runit/toren-user-services) when
nothing else is supervising `~/.config/service`, starts and restarts both. The daemon does not
start or supervise Quickshell. The quickshell run script
([`system/runit/user-services/quickshell/run`](../system/runit/user-services/quickshell/run))
starts `quickshell -p /usr/share/toren/shell-desktop` unless `TOREN_SHELL_DIR` names another
directory. There is no other desktop shell to choose. The daemon asks the desktop there
(`desktop_shell_root`, `/usr/share/toren/shell-desktop` unless `TOREN_DESKTOP_SHELL_DIR` is set)
to lock, and whether it is back after a reload; Settings is in `/usr/share/toren/shell`
(`shell_root`, overridden by `TOREN_SHELL_DIR`, in `desktop/cmd/toren-shell/src/paths.rs`).

The daemon also keeps the logs in `~/.local/state/toren` small: one that passes 2 MB is cut to its
newest 512 KB (`cap_logs` in `desktop/cmd/toren-shell/src/qsruntime.rs`), when it starts and every
five minutes.

`toren-shell reload` runs `systemctl --user reload toren-shell.service`. Toren's `systemctl`
helper ([`system/helpers/systemctl`](../system/helpers/systemctl)) maps that user unit to the
`quickshell` service and `sv restart`s `~/.config/service/quickshell`. `toren reload` is a
different command: it `sv restart`s both `quickshell` and `torend`.

The `torend` run script
([`system/runit/user-services/torend/run`](../system/runit/user-services/torend/run)) resolves
`WAYLAND_DISPLAY` and `HYPRLAND_INSTANCE_SIGNATURE` from `$XDG_RUNTIME_DIR` when they are
unset, because the daemon talks to the compositor and can spawn `toren-lock` or `hyprlock`,
then execs the daemon either way. It registers its PolicyKit agent only when
`TOREN_POLKIT_AGENT=1`; the run script always sets `0`, so the desktop shell's agent
(`shell-desktop/modules/ii/polkit`) keeps the session's polkit slot.

The compositor is reached through `desktop/internal/wm`, in-process: `hyprctl` and Hyprland's event
socket. `toren wm` uses the same package.

## What each part talks to

| Part              | Talks to                                                                                      | Without it                         |
| ----------------- | --------------------------------------------------------------------------------------------- | ---------------------------------- |
| tray              | StatusNotifier on the session bus                                                             | empty tray                         |
| network           | NetworkManager (system bus), its DNS setting included                                         | no Wi-Fi controls                  |
| power profiles    | `org.freedesktop.UPower.PowerProfiles` (power-profiles-daemon), else `toren-sysd`             | control hidden                     |
| clipboard         | `wl-paste --watch`, `wl-copy`                                                                 | empty history                      |
| night light       | `toren-cmd-nightlight`, backend `gammastep`                                                   | control hidden                     |
| lock, sleep       | `toren-lock`, the desktop shell, then `hyprlock`; logind delay inhibitors and `PrepareForSleep` | falls back to the next locker; `lock` fails if none runs |
| palette           | `toren theme generate` / `render`                                                             | the desktop keeps its last palette |
| updates           | `toren status --json`                                                                         | no update glyph                    |
| polkit, keyring   | polkitd, `polkit-agent-helper-1`; gnome-keyring's prompter                                    | no auth dialog                     |
| key presses       | `/dev/input/event*`                                                                           | the topic says it cannot read them |
| weather, holidays | open-meteo; ipwho.is only for the location `auto`; nagerholidays.com; nothing while no location is set | quiet "set a location" state       |

A missing tool is detected and reported in the topic or the reply; the daemon never fails to start
over one.

## Running it by hand

Never against the live socket. A private runtime directory and session bus keep it away from the real
desktop:

From the repository root:

```
T=$(mktemp -d); mkdir -m 700 $T/run $T/home
XDG_RUNTIME_DIR=$T/run HOME=$T/home dbus-run-session -- \
    cargo run -p toren-shell -- daemon
```

`cargo test -p toren-shell -p toren-shell-lib -p toren-wm --locked` is hermetic.
