# Agent guide for the sysmon-glance plugin

This folder is a Toren shell plugin. If you are an AI agent editing it, follow
every rule below. They are the same rules `toren plugin audit` enforces.
Blocking findings make `audit` exit non-zero and make `toren plugin install`
refuse the tree. Warnings are printed and do not block install. This file is
self-contained: you do not need any other document to work here.

This repository copy is `plugins/sysmon-glance/`. `manifest.json` sets `id` to
`sysmon-glance`, `official` to false, hosts `topbarGlyph` and `desktopWidget`,
and entry points `service/Main.qml`, `content/Widget.qml` and
`content/Panel.qml`. `dependencies.commands` is empty. The service samples
`/proc/stat`, `/proc/meminfo` and `/sys/class/thermal/thermal_zone0/temp` through
`sh`, `awk` and `cat`, which are on the audit allowlist (R6). The panel runs
`toren-sysmon ui`; that name is not a command under `desktop/cmd/` and is not
on the allowlist, so `toren plugin audit` reports it as `undeclared-command`
(a warning). `files` is empty and there is no `assets/` directory. `toren
plugin new` does not write this folder.

## The rules

R1 Place. A plugin is one folder named after its id. Author a new one under
`$(xdg-user-dir DOCUMENTS)/toren-plugins/<id>/` (fallback
`~/toren-plugins/<id>/`); `toren plugin new <id>` creates it there. Never write
into `~/.local/share/toren/plugins/` (the install root; `toren plugin install`
owns it) or `/usr/share/toren/` (the shipped shell).

R2 Shape. `manifest.json` at the root; `service/Main.qml` (logic, no UI);
`content/Widget.qml` (the one view); optional `content/Panel.qml` (a bar panel);
`README.md`; `LICENSE`; `assets/preview-widget.png` (a real capture); scripts
only under `bin/` with a shebang and the exec bit. List every extra file in
manifest `files`. No symlinks anywhere in the tree: a symlink is a blocking
`symlink` finding and `install` refuses it.

R3 Id. Lowercase `[a-z0-9][a-z0-9-]*`, unique, not a built-in widget id.
The hosts a manifest may name are `framePopout`, `desktopWidget` and
`topbarGlyph`.

R4 Imports. Only `QtQuick*`, `Quickshell*`, `qs.PluginKit`,
`qs.PluginKit.Singletons`, and files inside the plugin folder. Never any other
`qs.*` module, `shell.*`, or a relative import that climbs out of the folder.
A plugin with legacy imports (e.g. `*.PluginKit`): change it to
`qs.PluginKit` (and `*.PluginKit.Singletons` to `qs.PluginKit.Singletons`).

R5 Settings. Declared in `metadata.settings` (types the bar accepts: toggle,
choice, multi, int, text; a plugin setting may also be `slider`). Read through
`pluginApi.pluginSettings` behind a default; written only through
`pluginApi.saveSetting(key, value)`. Never edit `shell.json`, `plugins.json`
or anything else under `~/.config/toren`.

R6 Commands. Every external program the plugin runs is in its own `bin/`,
listed in `dependencies.commands`, or on the audit allowlist: `sh`, `bash`,
`cat`, `awk`, `grep`, `sed`, `jq`, `head`, `tail`, `sleep`, `date`, `toren`,
`toren-shell`, `toren-plugins-place`, `toren-store`, `notify-send`,
`xdg-open`, `wl-copy`, `wl-paste`, `nmcli`, `pactl`, `playerctl`,
`brightnessctl`, `pkexec`. Anything else is a warning (`undeclared-command`)
and does not block install. No `sudo`, `doas`, `su`: those fail the audit.
A privileged action is allowed only through `pkexec`, only on an explicit click,
only when listed in manifest `capabilities.privileged` (exact command strings)
and explained in README.

R7 Network. A plugin has no network by default. Every host it talks to is
listed in `capabilities.network`. Piping `curl` or `wget` into a shell, or
`eval` of a `curl` substitution, is a blocking `pipe-shell` finding. A URL
whose host is not listed is a warning (`undeclared-host`), not a failed
install. No downloading and running code.

R8 Files. Write only under `pluginApi.stateDir`
(`$XDG_STATE_HOME/toren/plugins/<id>`), `$XDG_CACHE_HOME/toren/plugins/<id>`,
or a temp dir. Never touch `~/.ssh`, `/etc`, shell rc files, or another plugin's
folder.

R9 Shell. No `sh -c` with a string built from settings or program output
(injection). Pass argv arrays. A `sh` or `bash -c` whose argument is one
string literal is allowed; a built-up argument is a warning (`dynamic-shell`).

R10 Secrets and binaries. No tokens, keys or credentials in the tree; no
compiled binaries (ELF or Mach-O magic, or a `.so`, `.dylib` or `.exe`);
scripts only. A tree larger than 20 MB is a warning (`large-tree`).

R11 Honesty. `official` is never true for a community plugin. `author` is
`Name <mail>`. README says what runs, what it reads, what it writes, and every
privileged/network capability.

## Look

The shell is monochrome: black, grey and white, with ink weight, shape and
position doing the work a colour would. Draw with the kit's `Theme` tokens
(`import qs.PluginKit.Singletons`) and never hard-code a colour, a font or a
radius. The one colour a plugin may add is an error or warning state.

## The workflow

1. For a new plugin, `toren plugin new <id> [--bar|--desktop|--popout]`
   scaffolds the documents folder in R1 (`--bar` is the default and adds
   `content/Panel.qml`). This repository folder already exists; edit it here.
2. Edit: `service/Main.qml` for logic, `content/Widget.qml` for the view, and
   `content/Panel.qml` for the bar panel. Capture `assets/preview-widget.png`
   and list it in manifest `files`. This copy does not ship that image yet.
3. `toren plugin audit .` and fix every blocking finding (warnings are
   advisory but read them). `validate` is an alias of `audit`.
4. `toren plugin install . --bar --yes` to install it (`add` is an alias of
   `install`). This plugin declares `topbarGlyph`, so `--bar` applies. Then
   verify it on the bar and on the bar's Community page.
5. There is no `toren plugin share` command and no `export` command. Publishing
   a plugin to a catalogue is not part of `toren plugin`. Do not publish unless
   the user asks.

## What the host sets

Every entry point receives, from the host: `pluginApi` (see below), `s` (a scale
factor), `active`, `density`, and `widthBudget`. The widget also receives
`screen` (the monitor that copy is on); usually ignore it. Read them; never
assign them.

`pluginApi` exposes:

- `mainInstance`: the live `service/Main.qml` instance every view shares.
- `pluginSettings`: the resolved settings object; read behind a default.
- `pluginDir`: this plugin's folder.
- `stateDir`: `$XDG_STATE_HOME/toren/plugins/<id>`, created by the host. R8
  also allows the cache directory and a temp dir.
- `saveSetting(key, value)`: persist one setting.
- `panelOpen` (bool), `openPanel()`, `closePanel()`, `togglePanel()`: the bar
  panel controls (present but inert off the bar). The sanctioned widget click is
  `onClicked: pluginApi.togglePanel()`.
