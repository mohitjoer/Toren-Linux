# The Quickshell desktop

`shell-desktop/` is Toren's desktop, a complete Quickshell configuration: bar,
vertical bar, dock, right sidebar, overview and search, notifications, OSD, media controls,
cheatsheet, lock screen, session menu, region selector, screen corners, overlay widgets and
wallpaper selector. It is the only desktop shell Toren ships.
It is Toren's own code to change: edit any file directly.

## Crashes

If the desktop exits within 15 seconds three times in a row, it is restarted after a pause and
`~/.local/state/toren/quickshell.log` says why.

## Keyboard shortcuts

Toren's keybindings (`session/hyprland/binds.lua`) run `toren ipc call toren <function>`;
`toren/TorenBridge.qml` answers them in this desktop:

| Shortcut                     | Toren call                             | In the desktop                    |
| ---------------------------- | -------------------------------------- | --------------------------------- |
| Super+Space, 3 fingers up    | `togglePopover launcher`               | overview with search              |
| Super+Escape, Super+N        | `togglePopover quick`                  | right sidebar                     |
| 3 fingers down               | `search close`, or `toren-assistant`   | closes the launcher, else opens or closes the assistant |
| Super+Tab                    | `toggleOverview`                       | workspace grid                    |
| Alt+Tab, Alt+Shift+Tab       | `advanceSwitcher` / `reverseSwitcher`  | cycle windows                     |
| Ctrl+Alt+Delete              | `session`                              | session menu                      |
| Super+Shift+T                | `ocr`                                  | region selector, text recognition |
| Super+K                      | `toggleCheatsheet`                     | cheatsheet                        |
| Super+Shift+C, Super+Ctrl+V  | `toggleSurface clipboard`              | clipboard history, text and images |

## Toren's own pieces here

- `toren/TorenBridge.qml`: the keybinding calls above.
- `toren/HyprDispatch.qml`: turns the desktop's compositor commands into Hyprland 0.57's Lua
  dispatchers.
- `toren/hyprland.lua` (and `hyprland.conf` for an older Hyprland): the desktop's animations
  and layer rules in the compositor, loaded through
  `~/.config/toren/hyprland/shell.lua` while this is the desktop.
- `toren/themes.json`: the named looks `toren theme set` offers.
- `toren/first-run.sh`: the first login's setup.

Two apps carry this desktop's options: Toren Settings (Super+,), on its General page, and
Toren Tweaks, for how it looks. Material Symbols Rounded, Space Grotesk and JetBrains Mono NF ship with
Toren.

## Licence

This desktop is a modified version of a GPL-3.0 Quickshell configuration and is distributed
under the GPL-3.0 (`COPYING`); the rounded-polygon widgets in
`../modules/common/widgets/shapes/` are Apache-2.0 (`LICENSE.apache-2.0`). `LICENSING.md` at the
repository root carries the copyright notices.
