# Hyprland Compositor Plugins

> **Status:** not available on Toren Linux / Void yet. Void has no packaged
> Hyprland plugins (`system/packages-void.yaml` ships `hyprland` itself, but no
> `hyprland-plugin-*` package), and Toren does not build them, so the roster
> below currently reports every bundled plugin as `missing`. This page
> describes what the code does today and what is not supported.

Hyprland compositor plugins are native shared libraries (`.so`) loaded directly into the
compositor process space. They provide deep compositor-level capabilities that shell
widgets cannot provide on their own: window title bars (`hyprbars`) and window focus
flashes (`hyprfocus`).

This document describes how Hyprland plugins are reported and configured in Toren Linux.
For shell plugins written in QML / JavaScript that run inside Quickshell, see
[`docs/plugins.md`](plugins.md).

---

## Architecture & ABI Stability

Hyprland plugins are strictly ABI-locked to the exact build and git hash of the running
Hyprland compositor. A plugin `.so` built against a prior Hyprland version will fail to
load until it is rebuilt against the new headers. Toren does not build plugins itself
(see below), so a packaged plugin is only usable while its package is pinned to the
installed Hyprland build.

Toren's compositor-plugin subsystem lives in `desktop/cmd/toren-hubd/internal/wm/plugins.go`:

1. **The Hub Backend (`toren-hubd`)**: `toren-hubd desktop plugins list` builds a roster of
   the bundled plugins it knows about. Each row reports `installed`, `loaded`, `enabled`,
   its package name and on-disk path, and a `status` of `running`, `ready`, or `missing`
   (`missing` when no `.so` is found in the packaged plugin directories it searches).
   Rows always report `rebuildable: false` and `removable: false`, and the roster's
   toolchain block says building plugins from source is not supported on Toren.
2. **Settings store**: plugin switches and options are store keys under
   `wm.hyprland.plugins.<id>` in `~/.config/toren/desktop.json`, rendered by
   `toren-hubd` — see "Configuration & Settings Flow" below.
3. **No `hyprpm` integration**: Toren does not clone `hyprpm.toml` repositories, build
   them against system headers, or stage anything in `~/.local/share/hyprpm/`. The
   `rebuild`, `add`, and `remove` subcommands of `toren-hubd desktop plugins` exit with
   a "not available on Toren" error instead of pretending to work.

---

## Included & Curated Plugins

The roster in `plugins.go` knows exactly three bundled plugins, each expected as a
packaged `.so` (the `Package` column is the name the code looks up; no such package is
in `system/packages-void.yaml` yet, so all three currently report `missing`):

| Plugin          | Repository                | Description                                            |
| --------------- | ------------------------- | ------------------------------------------------------ |
| `hyprbars`      | `hyprwm/hyprland-plugins` | Title bars with close and maximise buttons             |
| `hyprfocus`     | `hyprwm/hyprland-plugins` | A brief flash or shrink on the window that takes focus |
| `hyprscrolling` | `hyprwm/hyprland-plugins` | A horizontally scrolling tiling layout                 |

Four further store blocks are kept only so older rices that name them still import:
`dynamicCursors`, `imgborders`, `hyprglass`, and `keysounds`. They have no package and
Toren does not build them; switching one on is reported by `toren-hubd desktop unhonored`
instead of taking effect. There is no `hyprtrails` entry anywhere in the roster.

---

## Configuration & Settings Flow

Compositor plugin settings ride Toren's compositor store (`desktop.json`):

1. Switches and options live under `wm.hyprland.plugins.<id>` (for example
   `plugin:hyprbars:bar_height` and `plugin:hyprbars:bar_text_size` are rendered from
   the hyprbars block, and `plugin:hyprfocus:focus_animation` from the hyprfocus block).
2. On save, `toren-hubd` renders committed changes to
   `~/.config/toren/hyprland/settings.conf`, emitting a `plugin = <path>` load line only
   for a plugin whose `.so` actually exists on disk — a switched-on but uninstalled
   plugin becomes an explanatory comment instead of a load error.
3. Applying the store reloads the compositor config when a session is live and syncs the
   plugin set (`syncPlugins` loads or unloads plugins through `hyprctl plugin load|unload`
   and pushes their options), so enabled, installed plugins take effect without
   restarting the session. With no live compositor socket, every `hyprctl` call is skipped.

---

## Adding Custom Plugins

Adding a plugin from git is not supported on Toren:

- `toren-hubd desktop plugins add <git-url>` (and `rebuild` / `remove`) exits with an
  error: plugins are the packaged ones, pinned to the installed Hyprland.
- A git-added plugin left in the store is reported by `desktop unhonored` as
  "Plugins added from git are not supported on Toren."
- There is no **Add from Git** flow and no `hyprpm.toml` build chain to invoke.

Supporting a new compositor plugin means shipping a Void package that installs its `.so`
into the directories the roster searches (`/usr/lib/*/hyprland/plugins/`,
`/usr/lib/hyprland/plugins/`, `/usr/local/lib/hyprland/plugins/`) and adding it to the
bundled roster in `plugins.go` — until then it will report as `missing`.
