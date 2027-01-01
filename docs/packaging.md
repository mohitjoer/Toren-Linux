# Packaging & XBPS Repository Architecture

Underneath, Toren Linux builds and distributes system components, desktop shells, and tools
as **XBPS (X Binary Package System)** binary packages. On a running system, users install and
manage packages with `tpm`.

The packaging infrastructure resides in `packaging/xbps/`. The machine package is one, `toren`. `packaging/xbps/build-repo.sh` builds it with `xbps-create` from the staging tree `installation/apply-repo.sh` fills. It is not a void-packages template.

---

## Package Templates

Two void-packages templates live under `packaging/xbps/`, for a void-packages checkout. They are separate from the `toren` package.

| Package Template       | Description                                                                                                                                          |
| ---------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- |
| `toren-prowl/template` | `toren-prowl`, the masked project search served to coding agents over MCP. Source is Toren-Linux/Toren-prowl.                                        |
| `ananicy-cpp/template` | `ananicy-cpp`, the auto-nice daemon. The recipe turns systemd off (`-DENABLE_SYSTEMD=OFF`) and installs a runit service.                            |

The `toren` package also carries the `toren-prowl` binary. `installation/apply-repo.sh` and the ISO (`installation/build-iso-void.sh`) build it with `packaging/xbps/build-prowl.sh` from `$TOREN_PROWL_SRC`, a checkout beside this repository (`../Toren-prowl`, `../toren-prowl`, or `../prowl`), or a shallow clone of Toren-Linux/Toren-prowl. `build-repo.sh` refuses a stage that has no `usr/bin/toren-prowl`. The template builds `toren-prowl` as its own package.

It carries `toren-yazi` (Toren Files, the default file manager), `toren-viewer` (Toren Viewer, the default app for pictures, documents, video and sound), `toren-connect` (the phone service behind Settings > Phone), `toren-assistant` (the chat panel on Super+Z), and `tpm` (the package manager) through `packaging/xbps/build-app.sh`, which downloads the x86_64 binary that `Toren-Linux/Toren-yazi`, `Toren-Linux/Toren-viewer`, `Toren-Linux/Toren-connect`, `Toren-Linux/Toren-assistant`, or `Toren-Linux/tpm` publishes in its `toren-linux` release and verifies its checksum. A checkout beside this repository is built instead when there is one, and the source is cloned only when the download fails and no installed commit is recorded. `build-repo.sh` and the ISO build fail without them. A running system keeps the installed commits in `/var/cache/toren/toren-yazi.commit`, `toren-viewer.commit`, `toren-connect.commit`, `toren-assistant.commit`, and `tpm.commit`, so an update downloads one only when it changed.

---

## Building Binary Packages & Repository (`build-repo.sh`)

Binary packages are created using `xbps-create` and indexed with `xbps-rindex`.
The build workflow is driven by `packaging/xbps/build-repo.sh`.

### Package Build Pipeline

1. **Compilation**: `installation/apply-repo.sh` builds the Rust control binaries with `cargo` from the workspace at the repository root (`Cargo.toml`: `toren`, `toren-sysd`, `toren-userd`, `toren-hubd`, `toren-shell`, `toren-wallpaper`, `toren-agent`), plus `toren-store` from `desktop/cmd/toren-store/` (excluded from the root workspace) and `toren-prowl` from its own repository. On a running system it first tries to download a signed bundle with `packaging/xbps/tools.sh fetch`. `toren-yazi`, `toren-viewer`, `toren-connect`, `toren-assistant`, and `tpm` are updated through `packaging/xbps/update-apps.sh`. On a running system the build directory is kept in `/var/cache/toren/cargo-target`, so an update recompiles only what changed, and the Rust build is skipped when none of the paths in `packaging/xbps/tools.sh` (`Cargo.toml`, `Cargo.lock`, `rust-toolchain.toml`, `desktop`, `system/hardware/Cargo.toml`, `system/hardware/src`, `system/plymouth/toren/logo.png`) changed since the commit in `/usr/share/toren/applied-commit` and every binary is installed (`TOREN_FORCE_BUILD=1` rebuilds anyway). Delete that directory to reclaim its space; the next update rebuilds from scratch.
2. **Directory Staging**: Files are placed into target staging roots following Void filesystem hierarchy (`/usr/bin/`, `/usr/share/toren/`, `/etc/sv/`). `build-repo.sh` refuses a stage missing `usr/bin/toren`, `usr/bin/toren-session`, `usr/bin/toren-prowl`, `usr/bin/toren-yazi`, `usr/bin/toren-viewer`, `usr/bin/toren-connect`, `usr/bin/toren-assistant`, `usr/bin/tpm`, `usr/share/toren/session/toren-activate`, `usr/share/toren/shell-desktop/shell.qml`, `usr/share/toren/hyprland/hyprland.lua`, `usr/share/toren/hyprland/hyprland.conf`, or `usr/share/toren/migrations`. `usr/bin/toren`, `usr/bin/toren-session`, `usr/bin/toren-prowl`, `usr/bin/toren-yazi`, `usr/bin/toren-viewer`, `usr/bin/toren-connect`, `usr/bin/toren-assistant`, `usr/bin/tpm`, and `usr/share/toren/session/toren-activate` must be executable.
3. **Metadata Specification** (from `build-repo.sh`):
   - `architecture`: `x86_64`
   - `pkgver`: `toren-0.1.<commits>_1` (`0.1.` plus the number of commits on the branch, revision `1`). `TOREN_PKG_VERSION` overrides the `0.1.<commits>` part.
   - `maintainer`: `mohitjoer <mohitjoe.r@gmail.com>`
   - `license`: `GPL-3.0-only`
   - `homepage`: `https://torenlinux.dev`
   - `short_desc`: `Toren Linux: the desktop, its tools, and its system configuration`
   - depends: `hyprland>=0.57`, `hyprland-guiutils>=0`, `quickshell>=0`, `seatd>=0`, `turnstile>=0`
4. **Package Creation**:
   ```sh
   xbps-create \
     -A x86_64 \
     -n "toren-0.1.<commits>_1" \
     -s "Toren Linux: the desktop, its tools, and its system configuration" \
     -m "mohitjoer <mohitjoe.r@gmail.com>" \
     -l "GPL-3.0-only" \
     -H "https://torenlinux.dev" \
     -D "hyprland>=0.57 hyprland-guiutils>=0 quickshell>=0 seatd>=0 turnstile>=0" \
     -F "$conf_files" \
     "$STAGE"
   ```
   Files under `/etc` other than `/etc/sv` are passed with `-F`, so xbps keeps a locally edited file and installs the new copy beside it. Service scripts in `/etc/sv` always update. Before creating the package, `build-repo.sh` removes `etc/nftables.conf` and `etc/turnstile/turnstile.conf`: other packages own those paths. It retains up to 3 versions per package name before running `xbps-rindex -c` and `-r`.
5. **Repository Indexing** (signing only when `XBPS_SIGNING_KEY` names a private key):
   ```sh
   xbps-rindex -a "toren-0.1.<commits>_1.x86_64.xbps"
   xbps-rindex --sign --signedby "Toren Linux" --privkey "$XBPS_SIGNING_KEY" "$OUT_DIR"
   xbps-rindex --sign-pkg --privkey "$XBPS_SIGNING_KEY" "$OUT_DIR/toren-0.1.<commits>_1.x86_64.xbps"
   ```

---

## Target System Configuration

The published repository, how it is signed, and how machines are pointed at it
are in [`package-repo.md`](package-repo.md). The package is one, `toren`:

```sh
sudo tpm install toren     # once the repository is configured
```
