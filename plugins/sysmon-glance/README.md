# Sysmon Glance

A Toren shell plugin (`sysmon-glance`): a compact CPU, memory and temperature
readout for the bar (`topbarGlyph`) and desktop widget hosts, with a panel of
system vitals.

## What it does

- **Service** (`service/Main.qml`): the logic, no UI. Every 2 seconds it runs
  one shell command that samples `/proc/stat` (twice, 0.2 seconds apart, to
  compute CPU percent), `/proc/meminfo` (memory percent) and
  `/sys/class/thermal/thermal_zone0/temp` (CPU temperature, when readable),
  and holds the results as `cpuPercent`, `memPercent` and `cpuTemp`. Views
  read this state through `pluginApi.mainInstance`. The `gpuPercent` property
  exists but the service never updates it, so it stays at `0`.
- **Widget** (`content/Widget.qml`): the one view the host mounts. It shows a
  diamond mark followed by `CPU <n>%  RAM <n>%` and, when the `showTemp`
  setting is on and a temperature was read, ` <n>°C`. A left click toggles the
  panel through `pluginApi.togglePanel()`.
- **Panel** (`content/Panel.qml`): the bar panel the host renders under the
  glyph when this plugin is on the bar. It shows `SYSTEM VITALS` bars for CPU
  load (with the temperature alongside, when read), memory, and GPU
  utilization — the GPU bar is bound to `gpuPercent`, which stays `0%` as
  shipped (see above). Its `OPEN RESOURCE MONITOR` button runs
  `toren-sysmon ui` detached and closes the panel.

## What it reads and writes

- Reads CPU, memory and temperature from `/proc/stat`, `/proc/meminfo` and
  `/sys/class/thermal/thermal_zone0/temp` via a `sh -c` command using `awk`
  and `cat`, and reads its settings through `pluginApi.pluginSettings`. Note
  that `manifest.json` sets `dependencies.commands` to an empty list, so the `sh`, `awk`
  and `cat` programs it runs, and the `toren-sysmon ui` command the panel
  launches on click, are not listed there.
- Writes no settings and no files: it never calls
  `pluginApi.saveSetting()` and never writes under `pluginApi.stateDir` or
  anywhere else.
- No network access (no hosts are listed in `capabilities.network`) and no
  privileged actions (nothing is listed in `capabilities.privileged`; it never
  runs `pkexec`).

## Settings

As declared in `metadata.settings` in `manifest.json`:

| key             | type   | default | description                                                                 |
| --------------- | ------ | ------- | --------------------------------------------------------------------------- |
| showTemp        | toggle | true    | Display CPU Temperature in the widget (the panel always shows it when read) |
| pollIntervalSec | int    | 2       | Poll Interval (seconds), min 1, max 10 — declared in the manifest, but the service timer is fixed at 2000 ms and does not read this setting yet |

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
