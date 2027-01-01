# Toren Store

Toren Store is the package and customization showroom window and CLI data plane for Toren Linux. It provides browsing, discovery, and management of native packages, plugins, themes, and UI customizations, with privilege escalation safely handled through polkit.

The canonical standalone repository is hosted at **[github.com/Toren-Linux/toren-store](https://github.com/Toren-Linux/toren-store)**.
The tree in this repository keeps byte-identical mirrors of the standalone store:

- `desktop/cmd/toren-store/` mirrors `cmd/toren-store/` (a Rust crate mirror)
- `shell/store/` and `shell/store.qml` mirror `ui/`
- `desktop/catalog/` mirrors `catalog/`

CI parity is checked by `.github/workflows/store-sync.yml` on pushes and pull requests that touch the store tree (`desktop/cmd/toren-store/`, `shell/store/`, `shell/store.qml`, `desktop/catalog/`, and the workflow itself), and once a day.

| Component                     | Path                                                            | Function                                                                                   |
| ----------------------------- | --------------------------------------------------------------- | ------------------------------------------------------------------------------------------ |
| `toren-store` | `desktop/cmd/toren-store` (binary `/usr/bin/toren-store`) | The Rust data plane: catalogue, search, check, install, remove, open, settings. |
| Store Window                  | `shell/store.qml`, `shell/store/` (`/usr/share/toren/shell/store.qml`, `/usr/share/toren/shell/store/`) | Quickshell showroom window: discover stage, search shelf, product overlays. The launcher and `toren-store open` both start `/usr/share/toren/shell/store.qml`. |
| Catalog                       | `desktop/catalog/` (`/usr/share/toren/store/catalog/`)          | Local catalogue JSON (`plugins/`, `barstyles/`, `dockstyles/`). Updated without recompilation. |
| Launcher                      | `session/toren-store` (`/usr/share/toren/session/toren-store`)  | Starts the store window under a single-instance lock.                                      |

## How an Install Happens

The store UI executes `toren-store install CATEGORY ID`. The data plane outputs JSON progress events on stdout (`{"stage":"...", "percent":...}`) and status or error messages on stderr.

Before a non-app install, the window-manager gate (below) can refuse the item. Native `apps` skip that check.

### The window-manager gate

A catalogue item may name the window manager it was written for (`requiredWindowManager`). `toren-store install` reads the running provider from `toren wm status` (`Provider: <name>`) and refuses the install when the names differ. An item that names no manager is installed on any session. A missing or unreadable `toren wm status` leaves the item installable. Removal goes straight to the provider, so an installed copy can still be removed. `apps` skip this check.

### 1. Applications (`apps`)

The apps shelf mixes curated native packages with Flatpak application ids.

1. Native packages are queried with `xbps-query`. When `/usr/bin/tpm` is installed (and `tpm version` starts with `tpm `), packages are changed with `/usr/bin/tpm install -y --from void ID` or `/usr/bin/tpm remove -y --from void ID`; otherwise `toren-store` falls back to `xbps-install -y` or `xbps-remove -y`.
2. Those transactions run through `pkexec`, which asks the desktop authentication agent (`toren-shell`'s polkit agent). This path is separate from `toren pkg`, which runs `xbps-install` or `xbps-remove` behind `sudo` in the terminal (`desktop/cmd/toren/src/pkg.rs`).
3. A native install emits `AUTHORIZING`, then `INSTALLING`. A native removal emits `AUTHORIZING`, then `REMOVING`.
4. When `pkexec` exits 126 or 127, the store reports that authorization was declined or that no authentication agent is running.
5. An id with at least three dot-separated labels (the Flatpak application-id shape, such as `org.mozilla.firefox`) is installed or removed with `flatpak` for the current user. Install adds the `flathub` remote when it is missing (`flatpak remote-add --user --if-not-exists`), then runs `flatpak install --user -y --noninteractive flathub ID`. Install emits `AUTHORIZING` then `INSTALLING`; removal runs `flatpak uninstall --user -y --noninteractive ID` and emits `REMOVING`.
6. `toren-store` ignores `SIGPIPE` and `SIGHUP` so a package transaction continues if the window closes. `SIGTERM` and `SIGINT` cancel it.

### 2. Plugins (`plugins`)

Plugins extend Toren Linux capabilities:

1. The catalogue entry references the canonical upstream repository.
2. The store runs `toren plugin install <upstream> --yes` (removal runs `toren plugin remove <id>`). If the repository has no `manifest.json` at its root, the store clones it to a temporary directory and installs from `metadata.path`, `plugins/<id>`, or `<id>`.
3. Installed plugins reside in `~/.local/share/toren/plugins`.

### 3. Themes (`barstyles`, `dockstyles`)

The Themes page holds the styles of the bar and of the dock:

1. Each entry in `desktop/catalog/barstyles/` and `desktop/catalog/dockstyles/` names the desktop settings it stands for (`metadata.settings`).
2. Apply (`toren-store install barstyles ID`) writes those, and only those, into `~/.config/toren/desktop/config.json`, which the desktop follows live.
3. Styles are part of the desktop, so they cannot be removed. Wallpaper looks are not in the store: they are in Settings (Appearance) and `toren theme`.

## CLI Commands

```text
toren-store catalog [--refresh] [--category ID]    JSON: categories and items
toren-store check                                  JSON: {"revision","updateAvailable","offline"}
toren-store details apps ID                        JSON: everything known about one app
toren-store search QUERY                           JSON: {"items": [...]} from xbps and flatpak
toren-store install CATEGORY ID                    Streamed progress lines on stdout, status on stderr
toren-store remove CATEGORY ID                     Streamed progress lines on stdout, status on stderr
toren-store open SECTION                           discover | library | window section
toren-store settings CATEGORY [ID]                 Hub page for that category via toren-shell hub open; the id is unused
toren-store --version                              the version the About page shows ("i" in the header)
```

### Catalog Categories

- `apps`: Curated desktop applications, native packages and Flatpak ids, with summaries, descriptions, and install status from `xbps-query -l` or `flatpak list`.
- `plugins`: Toren Linux plugins whose catalogue entries name an upstream repository. The shipped entries are `github-graph`, `media-hud` and `sysmon-glance`; the plugins themselves live in the `toren-store` repository. A plugin with a desktop view is turned on once it is installed.
- `barstyles`, `dockstyles`: How the bar and the dock look. Pictures come from the `images` branch of the `toren-store` repository.

### App Details

`details apps ID` is what a product page shows beyond the catalogue row:
description, developer, licence, newest version and its date, sizes, pictures
and links. It prints one JSON object at once from what is on disk. It prints
it again after downloading Flathub's app list if that list was missing, and
again when `flatpak remote-info --user flathub ID` returns sizes for a Flatpak.
Flathub apps are described by the AppStream file flatpak keeps beside its
icons. A Void package takes homepage, changelog, licence and sizes from
`xbps-query -R --show` (falling back to `xbps-query --show`), and text and
pictures from the same app's Flathub entry; command-line tools without one are
described in `src/app_notes.rs`. Pictures are named by address and loaded by the
window, which needs Qt's TLS plugin (`qt6-plugin-tls-openssl`).

## Revisions and Update Checks

Every freshly built catalog computes a deterministic revision hash (SHA-256 over item attributes, versions, manifests, and declared links).

- Viewing the catalog acknowledges the revision at `~/.cache/toren-store/seen-revision`.
- `toren-store check` inspects the active catalog and reports `{"revision","updateAvailable","offline"}`.
- The store window does not use `check`: it builds the catalog each time it opens and after every install or removal. "Check for updates" on the Library page builds it again.

## Search

`toren-store search <query>` runs `xbps-query -Rs` and, when `flatpak` is installed, `flatpak search`. Hits are ranked exact name, then prefix, then substring, capped at 60, and each row includes installed state from `xbps-query -l` or `flatpak list`.

## Deep Links & Settings Navigation

- `toren-store open SECTION` starts `session/toren-store` (the single-instance lock drops a second start) and then calls `quickshell ipc` `nav open` on that section. The section is required. Accepted names include `discover`, `library`, `apps`, `themes` (the bar and dock styles), and `plugins`.
- `toren-store settings CATEGORY [ID]` runs `toren-shell hub open` on the Hub page for that category: `barstyles`, `dockstyles`, `themes` and `rices` open `appearance` (which Settings maps to `desktop-shell`), `plugins` and `bundles` pass `addons` (Settings currently has no `addons` page), and `fastfetch` opens `fastfetch`. The optional id is accepted and left unused. Any other category is rejected.

## Test Suite

```sh
# Data plane verification
cargo fmt --manifest-path desktop/cmd/toren-store/Cargo.toml --check
cargo test --manifest-path desktop/cmd/toren-store/Cargo.toml --locked

# UI logic verification
node --test shell/store/lib/store.test.mjs
```
