# Installing apps

## The Store

Open **Store** from the launcher to browse and install apps, themes and
plugins. From a terminal: `toren-store search NAME`,
`toren-store install CATEGORY ID`.

## Already installed

The defaults are Ghostty for the terminal, Brave for the browser and
Toren Files (`toren-yazi`) for files. Pictures, PDFs, documents, spreadsheets,
text, video and sound open in Toren Viewer (`toren-viewer`). It only shows files; to edit
text, use Neovim (`EDITOR`/`VISUAL` are `nvim`), or make it the app for text files in
**Settings > Apps > Default apps**.

Brave comes with the ISO. No package repository Toren uses carries it, so Toren
packages the official build itself, and `sudo toren update` keeps it current. A
machine installed before Brave was the default keeps the browser it has.

## Bundles: many apps in one command

```sh
toren bundle                 # the list
toren bundle show gaming     # what one installs
toren bundle install gaming  # install it
```

| Bundle   | Installs                                                                                                    |
| -------- | ----------------------------------------------------------------------------------------------------------- |
| gaming   | Steam, Lutris, Heroic, RetroArch, MangoHud, GameMode, Gamescope, Wine, 32-bit graphics drivers for your GPU |
| dev      | C/C++, Go, Rust, Node.js, Python, Docker with Compose, common CLI tools                                      |
| editors  | Helix, Emacs, Visual Studio Code (Neovim is already installed)                                               |
| apps     | Signal, Discord, Spotify, Obsidian, Dropbox, Bitwarden, Tailscale                                           |
| creative | GIMP, Inkscape, Krita, Blender, OBS Studio, Kdenlive                                                        |
| office   | LibreOffice, Xournal++, Simple Scan, printing                                                               |

A snapshot is taken first, so `sudo toren rollback --system` can undo it.

## Single packages

```sh
tpm search NAME                    # search Void, Toren and Flathub
tpm install NAME                   # install (from Flathub: --from flathub or the full ID)
tpm remove NAME                    # remove
flatpak install --user flathub ID  # install directly from Flathub
```

`toren clean` removes packages nothing needs any more and the download cache.
**Settings > System > Storage** shows what takes the space.
