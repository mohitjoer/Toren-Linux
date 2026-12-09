# The Hub backend

`toren-hubd` is the data plane of Toren Settings. The Hub's QML never edits a file: it runs
`toren-hubd <verb>`, which prints JSON or changes one store, and that is the only writer of
what it edits. It was originally ported from another project's hub with the same verbs and the same shapes;
`desktop/cmd/toren-hubd/CONTRACT.md` lists every place that differs and every verb that is
dropped, and is what the Hub pages are written against.

| Piece               | Where                                | Job                                                                                                                          |
| ------------------- | ------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------- |
| the verbs           | `desktop/cmd/toren-hubd/*.go`        | one file per area: `desktop`, `outputs`, `keybinds`, `rice`, `import`, `lighting`, `gpu`, `cpu`, `fastfetch`, `profile`, ... |
| the compositor seam | `desktop/cmd/toren-hubd/internal/wm` | what the compositor can do, the neutral store, and the hyprlang and Lua it is rendered into                                 |
| the stores          | `~/.config/toren/`                   | `desktop.json` (window and input settings), `hub.toml` (Hub state), `outputs-applied.json`, `anim-preset`                    |
| the output          | `~/.config/toren/hyprland/`          | generated `settings.conf`, `settings.lua`, `rebinds.conf`, `rebinds.lua`; `user.conf` and `user.lua` are sourced after them |

## From a setting to the compositor

The original project ran a provider binary per compositor. Toren has one compositor, Hyprland
0.57 (`system/packages-void.yaml` pulls in `lua55` for it), so the provider is the `wm`
package, called in process. A save writes `desktop.json`, renders hyprlang
(`settings.conf`, `rebinds.conf`) and Lua (`settings.lua`, `rebinds.lua`), mirrors each into
`user_edits/hyprland/` so `toren materialize` cannot replace them with the packaged seeds, and
reloads. [`session/toren-session`](../session/toren-session) loads
`/usr/share/toren/hyprland/hyprland.lua` when `Hyprland --version` is 0.57 or newer, and
`hyprland.conf` on an older build. `hyprland.lua` sources `user.lua` after `settings.lua` and
`rebinds.lua`; `hyprland.conf` sources `user.conf` after `settings.conf` and `rebinds.conf`.
A slider drag writes nothing: the same options are sent as one Lua chunk with `hyprctl eval`
(`pushKeywords` in `desktop/cmd/toren-hubd/internal/wm/apply.go`).

Only what differs from the defaults is written. The defaults table (`defaultOverrides` in
`store.go`) mirrors the packaged Hyprland configuration, which keeps an untouched setting
falling through to the packaged value; when a packaged value changes, that table changes with it.

`settings.conf` is checked against the compositor's own parser, because Hyprland refuses a
whole file for one unknown option: the test runs `Hyprland --verify-config` over a file that
sets every option the generator knows. Window glow is not written and is listed by
`desktop unhonored` (the reason text still says Hyprland 0.53 has no window glow).

## Rebinds

Hyprland has no "move this bind to another chord". A rebind is an `unbind` of the shipped
chord and the same bind on the new one, so the backend has to know what the shipped bind does.
The hyprlang file reads that from the packaged `hyprland.conf` (and the files it sources) and
falls back to the words in `session/binds.json` when that file cannot be read. The Lua file
reads the action from the packaged `binds.lua`, and falls back to the hyprlang bind and then
the catalogue. The legend the Hub and the cheat sheet draw is `session/binds.json` joined with
`hyprctl binds -j`.

## Safety

No verb touches the compositor without a live session: `live()` dials
`$XDG_RUNTIME_DIR/hypr/<signature>/.socket.sock`, and with no socket `hyprctl` is not run, so
a save from a TTY or a test cannot reload anything. The suite sets its own runtime and config
directories and clears `HYPRLAND_INSTANCE_SIGNATURE` (`testmain_test.go`) and cannot reach the
real shell daemon or compositor from whatever environment it is started in.

A read of a verb whose backend Toren does not ship prints
`{"available":false,"reason":"..."}`. A verb that would change something returns an error
instead (`unavailable` in `desktop/cmd/toren-hubd/util.go`). That covers `voxtype` (dictation;
Toren does not ship the voxtype engine) and `gpu apply`, `gpu hook` and `gpu vm` (GPU
passthrough is not set up). `gpu mux` calls `toren-gpu mux`. Lighting talks to OpenRGB and the
aura helper (`lighting.go`, `openrgb.go`). A missing `toren-power` or `toren-gpu` is reported
the same way on the CPU and GPU verbs that call them.
