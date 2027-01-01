# Wallpaper

`toren-wallpaper` owns the wallpaper. It is a Rust daemon (`desktop/cmd/toren-wallpaper`, runit user
service `system/runit/user-services/toren-wallpaper`) ported from another project's wallpaper daemon; the picker is the ported
wall-ui (itself the skwd-wall picker), and the shell draws what the daemon publishes.

| Part                                                            | Where                                                                                           |
| --------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| daemon, socket `$XDG_RUNTIME_DIR/toren-wallpaper.sock`          | `desktop/cmd/toren-wallpaper`                                                                   |
| picker window (entry file at the shell root so `qs.*` resolves) | `shell/wallpaper-ui.qml`, `shell/wallpaper-ui/`, launcher `session/toren-wallpaper-ui`          |
| the surface that paints the frame                               | the desktop's `shell-desktop/modules/ii/background/Background.qml`; on the non-in-shell apply path, when the desktop shell is active, the daemon forwards the painted image to `shell-desktop/scripts/colors/switchwall.sh`, which also sets the colours |
| parallax                                                        | the desktop's own (`background.parallax.*`, **Settings → Appearance → Style**)                       |
| depth cut-out engine                                            | `shell/scripts/toren-stage` and `desktop/internal/shell-p2b-core/src/stage.rs` still compute it, but its renderer (`shell/modules/stage/`) went with Toren's own shell in `acca0f6`, so nothing draws it under the default desktop |

## Where things live

| What                                                                               | Path                                                                        |
| ---------------------------------------------------------------------------------- | --------------------------------------------------------------------------- |
| daemon config (`paths`, `restoreOnStartup`, `resource_tier`, `matugen.videoFrame`) | `~/.config/toren/toren-wallpaper.json`                                      |
| picker config (layout, transitions, day/night, sources)                            | `~/.config/toren-wallpaper-wall/config.json`                                |
| catalogue, thumbnails, stored choice (`outputs.json`), playlists, transcodes, logs | `~/.cache/toren/wallpaper/`                                                 |
| the wallpaper on screen, one absolute path                                         | `$XDG_STATE_HOME/toren-wallpaper`                                           |
| library                                                                            | configured `paths.wallpaper`; else an existing `~/Pictures/{Wallpapers,wallpapers,Wallpaper,wallpaper}` holding files; else the system library `/usr/share/toren/backgrounds` (installed from `public/wallpapers/`), then `/usr/share/backgrounds/toren`, then `/usr/share/backgrounds`; else an existing empty `~/Pictures/{Wallpapers,wallpapers,Wallpaper,wallpaper}` directory; finally `~/Pictures/Wallpapers` |

The look settings the picker shows (fit, video engine, transcode) are `wallpaper.*` in `shell.json`.
The picker changes them with `settings.patch` on `toren-shell.sock`; it never writes the file.

## The wire

One socket carries three things: `subscribe wallpaper` streams the full frame
`{default: ENTRY, outputs: {connector: ENTRY}}` (path, revision, fit, live, videoPath, mute,
volume, transition, depth), verb lines (`wallpaper set|random|next|ui|restore|repaint|resource|live-reload`,
`depth set|clear`) answer `ok`/`err ...`, and JSON-RPC lines (`status`, `state.get`, `state.set`,
`wall.*`, `playlist.*`, `pl.*`, `effects.*`,
`grade.*`, `optimize.*`, `video_convert.*`, `wm.*`) serve the picker, which also receives `toren-wallpaper.wall.*` events.

## The palette handshake

The daemon never computes colours. `toren-shell` subscribes to the `wallpaper` topic
(`desktop/cmd/toren-shell/src/wallpaper.rs` and `src/wiring.rs`); when the default slot's path or live flag changes it
schedules its theming pass, which runs `toren theme generate` on the picture (a clip's extracted
still) and renders the templates. The topic replays the current frame on every connect, so a
shell daemon that starts after the wallpaper still themes from it. Cut-outs come back the other
way: the shell daemon's stage worker sends `depth set <json>` / `depth clear`.

## What differs from the original project

- **Clips play in the shell.** The external C player is not built; with no
  live player on `PATH` the daemon forces `video_engine` to `in_shell` and publishes the clip as
  `videoPath` in the frame (`desktop/cmd/toren-wallpaper/src/config.rs` `wall_prefs`,
  `desktop/cmd/toren-wallpaper/src/apply.rs`). On the desktop shell the video path is
  `shell-desktop/scripts/colors/switchwall.sh` (`mpvpaper`, with `Background.qml` showing the
  extracted thumbnail); the picker previews that use QtMultimedia need Void's `qt6-multimedia`
  package, not `qml6-module-qtmultimedia`.
- **No upscale.** `waifu2x-ncnn-vulkan` is not in the Void archive, so the daemon has no
  `upscale.*` and the picker has no Upscale tab.
- **First start** paints the wallpaper `org.toren.shell` names (`wallpaper-path[-dark]`, so an
  adopted desktop keeps its background), else `wallhaven-jeeq.png` when the library has it, else
  the first static image in name order (`desktop/cmd/toren-wallpaper/src/apply.rs`,
  `default_wallpaper`). It reads the keys and never writes them.
- The Browse surface drops the original project's store source; Wallhaven, Steam, moewalls, motionbgs and GitHub
  repositories remain, all on demand.
- The picker's accent is the inverse plate, not a hue (`wallpaper-ui/qml/Colors.qml`).
