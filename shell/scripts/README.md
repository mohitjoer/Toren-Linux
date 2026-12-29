# shell/scripts

The helper scripts the shell and the compositor config call by bare name. The shell
runs under a user-level runit supervisor (`session/runit/toren-user-services`, services
in `system/runit/user-services/`), whose PATH has no `~/.local/bin`, so each one is
installed into `/usr/bin` (`installation/build-iso-void.sh` copies `shell/scripts/*`
there; `installation/apply-repo.sh` installs them the same way). Every script detects
its tools: a missing one is a notification (these run with no terminal to print to)
plus a stderr line, and exits 127. Where that line names a package, the table shows
the name the script prints. The
toren-hubd, toren-shell and Hyprland sides are reached directly (`hyprctl`,
`toren-shell`), not through a wrapper.

| script                                               | tools it needs                                                                                          | Package the script names                                                                                          |
| ---------------------------------------------------- | ------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| `toren-app`                                          | `jq`; `ghostty` then other terminals; `toren-yazi` then other file managers; `gtk-launch` for the browser     | not named                                                                                                         |
| `toren-summon`                                       | `hyprctl`, `jq`                                                                                         | not named                                                                                                         |
| `toren-sysinfo`                                      | `hyprctl`, `jq`, `xbps-query` (the package count)                                                       | not named                                                                                                         |
| `toren-profile-stats`                                | `hyprctl`, `jq`, `xbps-query`                                                                           | not named                                                                                                         |
| `toren-cmd-caffeine`                                 | `elogind-inhibit`, else `systemd-inhibit`; `setsid`                                                     | not named                                                                                                         |
| `toren-cmd-game-mode`                                | `hyprctl`, `powerprofilesctl`; optional `pkexec` helpers `toren-wifi-powersave` and `toren-game-tune`   | not named                                                                                                         |
| `toren-cmd-calc`                                     | `qalc`, else `python3`                                                                                  | not named                                                                                                         |
| `toren-cmd-ocr`                                      | `notify-send`, `tesseract`, `wl-copy`, `grim`, `slurp`                                                  | `libnotify`, `tesseract-ocr`, `tesseract-ocr-eng`, `wl-clipboard`, `grim`, `slurp`                       |
| `toren-cmd-qr-scan`                                  | `notify-send`, `zbarimg`, `wl-copy`, `xdg-open`, `grim`, `slurp`                                        | `libnotify`, `zbar`, `wl-clipboard`, `xdg-utils`, `grim`, `slurp`                                                 |
| `toren-cmd-google-lens`                              | `notify-send`, `curl`, `jq`, `xdg-open`, `grim`, `slurp`                                                | `libnotify`, `curl`, `jq`, `xdg-utils`, `grim`, `slurp`                                                  |
| `toren-cmd-songrec`                                  | `songrec`, `wl-copy`                                                                                    | `songrec`; `wl-clipboard`                                                         |
| `toren-cmd-folders`                                  | Papirus icons, `gsettings`, `jq`, `gtk-update-icon-cache`                                               | `papirus-icon-theme`                                                                                         |
| `toren-cmd-radio`                                    | `mpv`, `jq`; `yt-dlp` for the YouTube stations                                                          | `mpv mpv-mpris`                                                                                              |
| `toren-cmd-screenrecord`                             | `gpu-screen-recorder` when it is installed, else `wf-recorder`; `slurp`; `pactl`                        | `gpu-screen-recorder`, `wf-recorder`, `slurp`                                                                     |
| `toren-cmd-studiorecord`, `toren-cmd-edit-recording` | `toren-motion` (studio capture is `gpu-screen-recorder`)                                                | `toren-motion` has no package                                                         |
| `toren-cmd-recording-saved`                          | `notify-send`, `ffprobe`, `xdg-open`, `numfmt`, `wl-copy`                                               | not named                                                                                                         |
| `toren-cmd-discord-compress`                         | `ffmpeg`, `ffprobe`, `notify-send`                                                                      | `ffmpeg`                                                                                                          |
| `toren-cmd-brightness`                               | `toren brightness set`                                                                                  | not named                                                                                                         |
| `toren-cmd-nightlight`                               | `toren wm caps`, `toren wm act` (the provider's process, gammastep on this desktop)                     | not named; the script does not invoke `gammastep` itself                                                          |
| `toren-cmd-screensaver`                              | `quickshell`                                                                                            | not named                                                                                                         |
| `toren-eq`                                           | `jq`, `pipewire`, `pw-cli`, `pw-dump`, `pw-metadata`, `pactl`, `setsid`, `flock`                        | `pipewire`                                                                                                        |
| `toren-plugins-place`                                | `jq`, `flock`                                                                                           | not named                                                                                                         |
| `toren-reload-cover`                                 | `quickshell`, `setsid`                                                                                  | not named                                                                                                         |
| `toren-stage`                                        | `python3` ≥3.11 (or `uv` to provision one); `rembg` inside its venv                                     | `python3`                                                                                                         |
| `stash-install.sh`                                   | `pkexec`, `xbps-rindex` and `xbps-install` for a `.xbps`; `flatpak` and `bsdtar` optional               | `bsdtar`, `flatpak`, `polkit`                                                                                     |
| `stash-download.sh`                                  | `yt-dlp` (it expects `ffmpeg` on `PATH` for merges)                                                     | `yt-dlp`                                                                                                     |
| `stash-cobalt.sh`                                    | `curl`, `jq`, `ffmpeg`, `yt-dlp`                                                                        | `yt-dlp`                                                                                                     |
| `stash-cobalt-server.sh`                             | `docker` (directly, or via the `toren-docker` polkit helper)                                            | not named                                                                                                         |
| `stash-compress.sh`                                  | `ffmpeg`, `magick`                                                                                      | `ffmpeg`, `ImageMagick`                                                                                           |
| `localsend.sh`                                       | `python3`, `curl`, `openssl`, `ip`, `file`, `md5sum`                                                    | not named                                                                                                         |
| `cliphist-thumbs.sh`                                 | `cliphist`, `magick`                                                                                    | `cliphist`, `ImageMagick`                                                                                         |

`../bin/{claude,codex,opencode}-usage` write `~/.cache/claude-usage.json`,
`~/.cache/codex-usage.json` and `~/.cache/opencode-usage.json`. Nothing in this
tree reads those paths or starts the collectors, and nothing in `shell/scripts/`
runs them by name. Checks live in `system/helpers/tools/tests/`.
