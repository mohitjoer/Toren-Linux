# Media HUD

A Toren shell plugin (`media-hud`): a now-playing readout for the bar
(`topbarGlyph`) and desktop widget hosts. It shows the current track title
(and artist, when enabled) from the system media player, and its panel offers
previous / play-pause / next controls.

## What it does

- **Service** (`service/Main.qml`): the logic, no UI. Every 2.5 seconds it runs
  `playerctl status`, `playerctl metadata title` and
  `playerctl metadata artist`, and holds the results as `status`, `title` and
  `artist` (`isPlaying` is true when the status is `Playing`). Its
  `togglePlay()`, `nextTrack()` and `prevTrack()` functions run
  `playerctl play-pause`, `playerctl next` and `playerctl previous`
  respectively. Views read this state through `pluginApi.mainInstance`.
- **Widget** (`content/Widget.qml`): the one view the host mounts. It shows a
  music-note glyph (`♪` while playing, `■` otherwise) followed by the track
  title, or `title — artist` when the `showArtist` setting is on and an artist
  is present, or `MEDIA` when there is no track title. A paused player that
  still has a title keeps that title, with the square glyph. A left click toggles the
  panel through `pluginApi.togglePanel()`; it does not change playback state.
- **Panel** (`content/Panel.qml`): the bar panel the host renders under the
  glyph when this plugin is on the bar. It shows `NOW PLAYING`, the title and
  artist (falling back to `Not Playing` / `Unknown Artist`), and previous,
  play/pause and next buttons that call the service functions above.

There is no track-progress display and no volume control in this plugin.

## What it reads and writes

- Reads playback state by running `playerctl` (listed in
  `dependencies.commands` in `manifest.json`; also shipped via
  `system/packages-void.yaml`). It reads its settings through
  `pluginApi.pluginSettings`.
- Writes no settings and no files: it never calls
  `pluginApi.saveSetting()` and never writes under `pluginApi.stateDir` or
  anywhere else.
- No network access (no hosts are listed in `capabilities.network`) and no
  privileged actions (nothing is listed in `capabilities.privileged`; it never
  runs `pkexec`).

## Settings

As declared in `metadata.settings` in `manifest.json`:

| key        | type   | default | description                                  |
| ---------- | ------ | ------- | -------------------------------------------- |
| showArtist | toggle | true    | Show Artist alongside Track in the widget    |

## Preview

No preview image is shipped yet: there is no `assets/` folder in this plugin
and `manifest.json` lists no files under `files`. To add one, capture a real
screenshot of the widget, save it as `assets/preview-widget.png`, and list it
under `files` in `manifest.json`; a catalogue shows it next to the plugin.

## Build, check, install

```
toren plugin audit .
toren plugin install . --bar --yes
```

It lists on the bar's Community page. Publishing a plugin to a catalogue is
not part of `toren plugin` (there is no `toren plugin share` command); see
[`docs/plugins.md`](../../docs/plugins.md).

## Author

mohitjoer <mohitjoe.r@gmail.com> (as in `manifest.json`): this plugin is
community-made (`official` is false).
