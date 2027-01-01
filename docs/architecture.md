# Toren Linux architecture

Why Toren is built the way it is. Read this before designing or changing anything.

This document records **decisions, not aspirations**. Where a decision is settled it says so
and gives the reason. Where a question is open it says that too, so nobody re-litigates a
closed question or assumes an open one is closed.

Toren Linux is powered by a Void Linux x86_64 (glibc) base layer with runit service supervision and seatd seat management, paired with a bootable Live ISO (`build-iso-void.sh`) and automated installer (`toren install`).

---

## Settled decisions

| Decision                          | Choice                                                                                                                                                                                                                                                                         | Reason                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Base                              | Void Linux x86_64 (glibc)                                                                                                                                                                                                                                                      | Minimalist, stable glibc substrate providing complete compatibility for NVIDIA proprietary drivers, Steam, and modern runtimes without systemd overhead.                                                                                                                                                                                                                                                                                                    |
| Init System & Session Supervision | runit (system services in `/etc/sv/`) + turnstile (`backend = runit`, `manage_rundir = no`) + `toren-user-services`                                                                                                                                                            | System services live in `/etc/sv/`. turnstile (`session/turnstile/turnstile.conf`) runs `runsvdir` on `~/.config/service/` and does not mount `/run/user` (`manage_rundir = no`, so elogind keeps that directory). `toren-user-services` seeds the service directory and starts `runsvdir` only when turnstile is not already supervising it.                                                                                                                      |
| Seat Management                   | seatd (`LIBSEAT_BACKEND=seatd`) with fallback to elogind                                                                                                                                                                                                                       | Unprivileged Wayland session DRM master and input claiming without desktop environment bloat.                                                                                                                                                                                                                                                                                                                                                               |
| Filesystem & Storage              | Btrfs / ext4 with guided partitioning in installer                                                                                                                                                                                                                             | Robust root filesystem support with automated partitioning (`installation/toren-installer.sh`).                                                                                                                                                                                                                                                                                                                                                             |
| Disk Encryption & /boot Layout    | LUKS2 (argon2id) with unencrypted /boot                                                                                                                                                                                                                                        | Standardized LUKS2 container unlocked during early boot via dracut crypt module. A dedicated unencrypted 1 GiB /boot partition prevents dual-passphrase prompts and allows GRUB to load kernel/initramfs without Argon2 limitations. Snapshot boot entries (`40_toren_snapshots`) boot the active kernel against the restored root snapshot. If a rollback is necessitated by a broken kernel update, the previous kernel package must be held or selected. |
| Compositor                        | Hyprland                                                                                                                                                                                                                                                                       | Toren draws its own shell and does not need a stock one.                                                                                                                                                                                                                                                                                                                                                                                                    |
| Desktop shell                     | Quickshell (QML) — bar, dock, launcher, popouts, widgets; the lock screen is Toren Lock (its Quickshell `WlSessionLock` surface, with the desktop shell's own surface and then `hyprlock` as fallbacks) and the login screen a Quickshell surface on greetd. The **engine** is built by Toren; the **surfaces** are QML, much of it inherited code Toren maintains as its own | Compositor-agnostic, proven, and the design language already lives in QML/CSS. See [the shell](#the-shell) and [the desktops' inherited code](#the-desktops-inherited-code).                                                                                                                                                                                                                      |
| Control plane & State             | Rust — `toren`; `toren-sysd` (root daemon at `/run/toren/sysd.sock`); `toren-userd` (user session daemon); `toren-shell`; `toren-hubd`; `toren-wallpaper`; `toren-agent`; plus standalone Rust apps (`toren-store`, `toren-prowl`, `tpm`, `toren-yazi`, `toren-viewer`, `toren-connect`, `toren-assistant`) | Compiled native binaries built from the root Cargo workspace (`Cargo.toml`) and standalone repositories. |
| GPU & Power                       | `toren gpu` + `prime-run` offload; `toren power` for CPU governor and discrete GPU D3cold power management                                                                                                                                                                  | Low power drain on integrated graphics while enabling the discrete GPU on demand.                                                                                                                                                                                                                                                                                                                                                             |
| Terminal                          | Ghostty (shipped default, configured by Toren), with support for kitty, alacritty, wezterm, foot, konsole, gnome-terminal, and other terminals                                                                                                                                                               | GPU-accelerated and client-side rendered by default, while `toren-app` and `Settings > Default Apps` honor any terminal the user prefers.                                                                                                                                                                                                                                                                                                                     |
| File manager                      | Toren Files (`toren-yazi`, from `Toren-Linux/Toren-yazi`)                                                                                                                                                                                                                                                    | Default handler for `inode/directory` (`apps/mimeapps/toren-mimeapps.list`) and the only file manager shipped in the ISO (`installation/build-iso-void.sh`).                                                                                                                                                                                                                                                                                  |
| Browser                           | Brave (`brave-browser`, packaged by `packaging/xbps/build-brave.sh`)                                                                                                                                                                                                                                         | Default handler for HTTP/HTTPS links (`apps/mimeapps/toren-mimeapps.list`).                                                                                                                                                                                                                                                                                                                                                                   |
| User shell                        | zsh + starship                                                                                                                                                                                                                                                                 | Default interactive shell (`system/packages-void.yaml`).                                                                                                                                                                                                                                                                                                                                                                                      |
| Editor                            | Neovim (`nvim`)                                                                                                                                                                                                                                                                            | Default terminal and desktop text editor (`system/packages-void.yaml`, `installation/build-iso-void.sh`).                                                                                                                                                                                                                                                                                                                                     |
| Boot chain                        | GRUB EFI                                                                                                                                                                                                                                                                       | Reliable UEFI boot chain across NVMe/SATA drives.                                                                                                                                                                                                                                                                                                                                                                                                           |
| Login manager                     | `greetd` / tty1 autologin in Live ISO                                                                                                                                                                                                                                          | A PAM-speaking daemon that owns the VT and starts Toren's own Quickshell greeter; encrypted installs autologin once per boot through `[initial_session]`.                                                                                                                                                                                                                                                                                                      |
| Desktop services                  | pipewire + wireplumber, tlp, NetworkManager, seatd                                                                                                                                                                                                                             | Modern Wayland audio/video routing, power tuning, and network management.                                                                                                                                                                                                                                                                                                                                                                                   |
| Portals                           | `xdg-desktop-portal-hyprland` + `-gtk`, `gnome-keyring` for Secret interface                                                                                                                                                                                                   | Hyprland-native portal backend with GTK fallback; `session/toren-portals.conf` names `gnome-keyring` for `Secret`.                                                                                                                                                                                                                                                                                                                            |
| Package manager                   | [`tpm`](https://github.com/Toren-Linux/tpm), over XBPS and Flatpak, with first-party repository (`toren-xbps-repo`)                                                                                                                                                                                      | Native packaging via `xbps-create` and `xbps-rindex`.                                                                                                                                                                                                                                                                                                                                                                                         |
| Agent layer                       | Resident OS agent with a local knowledge vault                                                                                                                                                                                                                                 | Provides durable knowledge, self-diagnosis, and contextual assistance.                                                                                                                                                                                                                                                                                                                                                                                      |
| Support model                     | Tiered, not universal                                                                                                                                                                                                                                                          | No distro supports every laptop; claiming otherwise is dishonest.                                                                                                                                                                                                                                                                                                                                                                                           |
| Scope                             | Open source, all laptops                                                                                                                                                                                                                                                       | Hardware reach is the product.                                                                                                                                                                                                                                                                                                                                                                                                                              |
| Identity                          | Toren is the distribution; the base OS is the substrate                                                                                                                                                                                                                        | See [the base-layer boundary](#the-base-layer-boundary).                                                                                                                                                                                                                                                                                                                                                                                                    |
| Free software                     | Free at the distribution level, non-free declared per machine                                                                                                                                                                                                                  | See [firmware and free software](#firmware-and-free-software).                                                                                                                                                                                                                                                                                                                                                                                              |

### Rejected, and why

- **Owning the compositor.** Toren uses Hyprland. Forking a compositor puts a decade of
  undifferentiated work on the critical path for no user-visible gain.
- **GNOME.** Not GNOME Shell, not the GNOME daemons, not `xdg-desktop-portal-gnome`. Toren
  owns its own shell and its own surfaces. What that costs, and what it simplifies, is
  written up in [the portal seam](#the-portal-seam). The extensions that motivated this repo
  are archived in [`../agents/gnome-shell-notes.md`](../agents/gnome-shell-notes.md).
- **Multi-release ISO matrix.** Void rolling is the only base, for now. There is no
  second base release.
- **snap.** The overlay model gives better rollback, and leaving snapd off the boot path avoids
  running an extra daemon at startup.
- **Building the terminal.** Toren used to build and pin Ghostty from source, and no longer
  does. The archive carries Ghostty a version behind, and a version behind is a gap the user can
  see and the archive can close; a source pin is a liability that compounds every release cycle —
  build dependencies to carry and verify on each rebase, a rebuild when upstream's shader or SIMD
  requirements move, a tag to resolve, and a `toren-terminal` release to ship. It also handed
  Ghostty's "most recent LTS" floor a veto over `base.release`, which bought nothing. See
  [terminal: Ghostty](#terminal-ghostty).
- **A unified version manager (mise and friends) for all three languages.** Each language's
  own official tool is what its ecosystem expects; Toren should not put its own opinion in the
  way. See [runtime stack](#runtime-stack). (`system/packages-void.yaml` currently lists `mise`
  under `terminal-and-shell`.)
- **Claiming to be 100% free software.** Toren's own code and its own repository are free. The
  _image_ for a given machine may need firmware that is not. See
  [firmware and free software](#firmware-and-free-software).

---

## The base-layer boundary

Toren is the distribution. Void is its base layer — the substrate, not the identity. That
distinction only stays true if it is enforced, and the enforcement is a single rule:

> **Toren's packages write only to `/usr/share/toren/` and `/etc/toren/`. Never to another
> package's files.**

The moment Toren edits `/etc/NetworkManager/`, or patches a file inside `/usr/lib/`, it is no
longer building over the base layer — it is forking it. The cost arrives later and all at
once: every rebase onto a newer Void release becomes a merge conflict across files nobody
remembered touching, and the release train stops.

Toren's packages follow from that rule:

- A base-layer package with the wrong configuration gets a **Toren's own config package**, or a
  drop-in shadowing it under a `toren-` name. It is never edited in place.
- A base-layer package that is merely missing something gets a `toren-` package that depends on
  it and supplements it.
- The only two directories Toren owns outright are `/usr/share/toren/` and `/etc/toren/`. Anything
  Toren needs outside them is a runit service directory (`/etc/sv/` or `~/.config/service/`), a GSettings schema, or an overlay the user
  controls.
- **Third-party content is content.** A vendored upstream tree, the patches on top of it and
  its licence texts are content, and they live under `/usr/share/toren/` like every other
  file Toren ships. They are not registrations and they are not exceptions: nothing in the
  vendored tree is written outside the two directories, and nothing outside them points at it
  except the shell's own entry point.
- Ship only what Toren needs from the base layer. Every package in the image is a liability on
  the next rebase; the manifest of what Toren installs is itself a reviewed artefact.

The vendored upstream tree is **content** under `/usr/share/toren/`, and that is the whole of
its boundary story. It is not a registration: a registration is a pointer a third-party binary
must find in a fixed directory, and the vendored tree is in none of those directories — it is
read by Toren's own shell, at a path Toren's own package lays down. The rule that applies to
it is the ordinary one. It is replaced on update, and a change to it is a configuration value,
an overlay, or a patch — never a hand edit.

The payoff is that rebasing Toren onto a newer Void release becomes a package-set change rather than a
merge. That is the difference between a distribution that can track its base and one that
slowly becomes an unmaintainable fork of it.

### The sanctioned list outside the boundary

Two rules cannot both be absolute. A handful of files have to sit outside `/usr/share/toren/`
and `/etc/toren/`, because the binaries that read them look nowhere else — a runit service
directory, a GLib schema directory, the login manager's fixed config directory. Those files are
**registrations**: pointers a third-party binary must be able to find.

So the boundary rule is enforced as a closed list rather than an absolute. Every path outside
the two directories must appear here, and a path that is not on this list is a boundary
violation until it is added:

| Path                                                                                                                                                                                                                                                                         | What it is                                                                                                                                                                                                                                                             | Why it cannot live under `/usr/share/toren/`                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `/usr/share/wayland-sessions/toren.desktop`, `/usr/share/wayland-sessions/toren-safe.desktop`                                                                                                                                                                                 | Session registration, including safe mode                                                                                                                                                                                                                              | The login manager scans the fixed `wayland-sessions` directory and nowhere else. Safe mode is `session/toren-safe.desktop`, `Exec=` `session/toren-session-safe`                                                                                                                                                                                                                                                                                                                                                    |
| `/usr/share/doc/toren/`                                                                                                                                                                                                                                                      | The copyright file and the licence texts                                                                                                                                                                                                                               | XBPS installs package documentation under `/usr/share/doc/<package>/`, and the copyright file is read from there                                                                                                                                                                                                                                                                                                                                                                                                   |
| `/usr/share/glib-2.0/schemas/org.toren.*.gschema.xml`                                                                                                                                                                                                                        | GSettings schemas                                                                                                                                                                                                                                                      | GLib compiles schemas from the fixed schema directory                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| `/etc/sv/toren-sysd`, `/etc/sv/toren-boot-guard`, `/etc/sv/toren-maintenance`, `/etc/sv/earlyoom`, `/etc/sv/scx-lavd`, `/etc/sv/ananicy-cpp`, and the user services seeded into `~/.config/service/`                                                                          | runit service registration                                                                                                                                                                                                                                             | runit supervises services from `/etc/sv/` (system) and `~/.config/service/` (user). `scx-lavd` and `ananicy-cpp` are linked only when their binaries exist; see [`system-services.md`](system-services.md). turnstile's own file is `/etc/turnstile/turnstile.conf` (`session/turnstile/turnstile.conf`)                                                                                                                                                                                                      |
| `/usr/share/xdg-desktop-portal/toren-portals.conf`                                                                                                                                                                                                                           | Portal backend preference                                                                                                                                                                                                                                              | The dispatcher reads it from a fixed directory                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `/etc/greetd/config.toml`                                                                                                                                                                                                                                                    | The login manager's configuration, opt-in: no package installs it, the installer copies it on a fresh system, and `toren greeter enable` prints the command for an existing one                                                                                         | greetd reads its configuration from that path by default                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `/boot/grub/grub.cfg`                                                                                                                                                                                                                                                        | Boot configuration                                                                                                                                                                                                                                                     | The boot loader reads its configuration from the boot volume, which the base layer's kernel packages already write to                                                                                                                                                                                                                                                                                                                                                                                              |
| `/usr/bin/toren`, `/usr/bin/toren-*`, `/usr/bin/tpm`, `/usr/bin/prime-run`, `/usr/bin/fan-profile`, and the helpers `/usr/bin/cliphist-thumbs.sh`, `localsend.sh`, `stash-cobalt-server.sh`, `stash-cobalt.sh`, `stash-compress.sh`, `stash-download.sh`, `stash-install.sh` | The executables: the control tools (`toren`, `toren-shell`, `toren-hubd`, `toren-wallpaper`, `toren-agent`, `toren-store`, `tpm`, `prime-run`, `fan-profile`), the window launchers, and the helper scripts the shell and the compositor call by bare name | `PATH` resolution looks nowhere else, and the shell runs under a user-level runit supervisor whose `PATH` has no `~/.local/bin`. This is the same constraint the rest of this list describes — a fixed location some other thing looks in — reached from the other direction: the others are files a binary _reads_, these are files the loader _runs_. Nothing about it makes the binary a registration, and nothing about it makes it acceptable for the binaries to be owned by anything but a `toren` package. |
| `/usr/share/applications/toren-hub.desktop`, `toren-store.desktop`, `btop.desktop`                                                                                                                                                                       | Desktop entries for the windows Toren adds                                                                                                                                                                                                                             | The launcher and every other desktop-entry reader scan `XDG_DATA_DIRS/applications` and nowhere else                                                                                                                                                                                                                                                                                                                                                                                                               |
| `/usr/share/applications/toren-mimeapps.list`                                                                                                                                                                                                                                | Default applications for Toren sessions                                                                                                                                                                                                                                | The XDG mime-apps lookup reads `<desktop>-mimeapps.list` from the data directories. Named for the desktop, it applies to Toren sessions only, and the user's own `mimeapps.list` still wins                                                                                                                                                                                                                                                                                                                        |
| `/etc/xbps.d/toren.conf`                                                                                                                                                                                                                                                     | First-party XBPS repo registration                                                                                                                                                                                                                                     | XBPS reads repository declarations from `/etc/xbps.d/` and nowhere else                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `/etc/runit/shutdown.d/00-plymouth.sh` | The shutdown splash | runit's stage 3 sources its hooks from this directory and nowhere else |
| `/etc/udev/rules.d/80-nvidia-pm.rules`, `/etc/udev/rules.d/99-battery-threshold.rules`                                                                                                                                                                                       | Hardware power management and battery udev rules                                                                                                                                                                                                                       | `udevd` reads hardware event and power management rules from `/etc/udev/rules.d/`                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `/etc/modprobe.d/nvidia-optimus.conf`                                                                                                                                                                                                                                        | Kernel module options for NVIDIA power management                                                                                                                                                                                                                      | `modprobe` / `kmod` parses module configuration parameters from `/etc/modprobe.d/`                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `/etc/sysctl.d/99-toren-performance.conf`, `99-toren-coredump.conf`, `99-toren-hardening.conf`                                                                                                                                                                                  | Kernel sysctl tuning, coredump handling, and hardening parameters                                                                                                                                                                                                       | `sysctl` reads system tuning directives from `/etc/sysctl.d/`                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `/etc/ananicy.d/00-toren-rules.rules`                                                                                                                                                                                                                                        | Process nice/scheduling autogroup rules for ananicy-cpp                                                                                                                                                                                                                | `ananicy-cpp` reads process priority rules from `/etc/ananicy.d/`                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `/etc/crypttab`                                                                                                                                                                                                                                                              | LUKS disk mapping                                                                                                                                                                                                                                                      | The early-boot crypt module reads mapped container UUIDs from `/etc/crypttab`                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `/etc/dracut.conf.d/40-toren-crypt.conf`                                                                                                                                                                                                                                     | Dracut crypt module configuration                                                                                                                                                                                                                                      | dracut reads initramfs module inclusion drop-ins from `/etc/dracut.conf.d/`                                                                                                                                                                                                                                                                                                                                                                                                                                        |

Content stays inside the two directories: the login surface's own files belong at
`/usr/share/toren/`, and everything greetd needs to point at belongs there too. The
configuration is exactly that: it lives at
`/usr/share/toren/session/greetd/config.toml`, and the installer (or the command
`toren greeter enable` prints) copies it to greetd's fixed path. A registration is a
pointer, never a place to put content — a file that grows past a few lines of pointer
belongs under `/usr/share/toren/` with a registration pointing at it.

The list used to carry `/usr/bin/toren-shell` and dropped it, because no such executable
existed: the shell is a QML configuration read by Quickshell, started by the user-level
runit supervisor as `quickshell -p /usr/share/toren/shell-desktop`, and the binary that runs
it is Quickshell's. The name has since been given to something real. `/usr/bin/toren-shell` is
the shell's Rust daemon and its command line, covered by the `toren-*` entry above; it is not
the executable that runs the QML. See [the shell](#the-shell).

**Runtime state is not a package file.** The daemon's socket lives at
`$XDG_RUNTIME_DIR/toren-shell.sock`, and the wallpaper daemon's and the agent's sit beside it
(`toren-wallpaper.sock`, `toren-agent.sock`), in the per-user runtime directory. They are not
on the list because they are not files a package installs: each daemon creates its socket at
run time, in a directory no package writes to, and it goes away when the session ends. A path
that exists only while the session does cannot be a registration, and a registration is by
definition a path that exists on every boot.

`toren doctor` reports drift between the registrations and the content they point at, the same
way it reports drift everywhere else.

---

## Layer map

Toren's layers, from bottom up.

| Layer                         | Owner                                                                                                   | Notes                                                                                                                                                                                                                                                                                                                           |
| ----------------------------- | ------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Kernel, firmware, boot        | `system/kernel/`, installer                                                                             | Pinned fleet, not a single kernel                                                                                                                                                                                                                                                                                               |
| Base system                   | Void packages                                                                                           | Unmodified; Toren adds only what it needs                                                                                                                                                                                                                                                                                       |
| Desktop services              | Toren + non-GNOME system services                                                                       | pipewire, wireplumber, tlp, NetworkManager, iwd, seatd                                                                                                                                                                                                                                                                          |
| Display                       | Hyprland                                                                                                | Behind a `toren wm` seam so it can be swapped                                                                                                                                                                                                                                                                                   |
| Shell surfaces                | Quickshell, over a ported shell tree and inherited code                                                 | Bar, dock, launcher, popouts, widgets, notifications, global shortcuts. The ported components are from the prior project ([`NOTICE.md`](../NOTICE.md)); the inherited ones are Toren's to maintain. See [the desktops' inherited code](#the-desktops-inherited-code) |
| Shell state & session daemons | `toren-userd` (`~/.config/service/toren-userd`), `torend` (`~/.config/service/torend`, runs `toren-shell daemon`) | The user session daemons. `toren-userd` watches `shell.json` to write GTK3/GTK4 `settings.ini` and `org.gnome.desktop.interface` GSettings, and forwards `sys_hardware` and `sys_power` calls to `toren-sysd`; `torend` provides streaming shell telemetry |
| System daemon & root control  | `toren-sysd` (`/etc/sv/toren-sysd`, socket at `/run/toren/sysd.sock`)                                   | The privileged root daemon. One Unix socket, line-framed JSON: handles `ping`, `hardware_scan`, and `set_power_profile` (it deliberately rejects package install/update actions) |
| Settings store                | GSettings / dconf, and `shell.json`                                                                     | One writer per setting (`toren config set`, `toren-userd`, `toren-shell`)                                                                                                                                                                                                                                                       |
| Control tools                 | `toren`, `toren-shell`, `toren-hubd`, `toren-userd`, `toren-sysd`                                       | The only writers                                                                                                                                                                                                                                                                                                                |
| Portals                       | `xdg-desktop-portal-hyprland` + `-gtk` + `gnome-keyring` (Secret). Preference file `toren-portals.conf` (`XDG_CURRENT_DESKTOP=Toren`) | See below                                                                                                                                                                                                                                                                                                                       |
| Updates                       | `toren update` · `rollback` · `doctor`                                                                  | Overlay model                                                                                                                                                                                                                                                                                                                   |

---

## The portal seam

Every GTK and Qt application reaches the desktop through `xdg-desktop-portal` rather than
the compositor directly. An app that has ever shown a file chooser, shared a screen, or asked
for a secret has gone through it. If this layer is wrong, a thousand apps break in a thousand
different ways, so it is worth getting right early.

Toren's stack, with each backend's interfaces verified against what it actually exports rather
than what its name suggests:

| Component                     | Interfaces it implements                                                                                           |
| ----------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| `xdg-desktop-portal`          | the dispatcher every application talks to                                                                          |
| `xdg-desktop-portal-hyprland` | ScreenCast, Screenshot, **GlobalShortcuts**, **InputCapture**                                                      |
| `xdg-desktop-portal-gtk`      | FileChooser, AppChooser, Print, Notification, Inhibit, Access, Account, Email, DynamicLauncher, Lockdown, Settings |

There is no GNOME in this stack, and that is deliberate. Earlier drafts ran
`xdg-desktop-portal-gnome`, which had to be convinced it was not on a GNOME session: it reads
`GDK_BACKEND` and `XDG_SESSION_TYPE`, and when it decides the session is incompatible it sets
a `settings_only` flag and exports almost nothing. Choosing not to ship GNOME at all removes
the problem instead of working around it.

`OpenURI` is not implemented by the GTK backend directly, but it only requires an
`AppChooser` backend, which the GTK backend does implement — so it resolves in practice.

### The Secret interface is a real gap

Earlier, no backend in the stack configured `org.freedesktop.portal.Secret`, so Flatpaks that
used the Secret interface (Firefox, Thunderbird, Evolution, VS Code) had nowhere to store a
password.

**Currently served by `gnome-keyring`.** `session/toren-portals.conf` maps
`org.freedesktop.impl.portal.Secret` to `gnome-keyring` (via
`/usr/share/xdg-desktop-portal/portals/gnome-keyring.portal`), and `toren doctor`
(`desktop/cmd/toren/src/portal_check.rs`) checks for that backend.
`xdg-desktop-portal-lxqt` remains listed in `system/packages-void.yaml` as an
alternative Secret backend that avoids pulling in KDE notification daemons.

**The configuration had been quietly wrong the whole time.** `portals.conf` named
`gtk` for Secret. gtk is installed, gtk's `.portal` file is present and readable,
and gtk does not implement Secret — so every other check passed, the file read as
though the interface were handled, and the gap stayed open. `toren doctor` now
reads each named backend's own `.portal` file and reports an interface the
backend cannot serve.

### The contract

An application that works on a stock desktop must work on Toren. That now holds for every portal
interface this desktop exposes, including Secret. A hardware report should ask contributors to
confirm portal behaviour, and a portal regression is a distribution-wide bug, not a cosmetic one.

`toren doctor` must assert that the portal configuration file is actually being read: the
per-desktop file name is derived from `XDG_CURRENT_DESKTOP`, and a session that does not
declare itself correctly falls back to `portals.conf` and silently uses the wrong backends.

It must also assert that each interface named in `portals.conf` is one the named backend
**actually implements**, read from that backend's own `.portal` file. Every gap above was a
configuration that looked correct: `Secret` named `gtk`, which does not implement it, and
`Access` was never named at all. Both files read as though the interfaces were handled.

Interfaces and portal capabilities:

- **Camera.** Settled: Camera capture is PipeWire's job. Camera is not an independent backend interface: `desktop-portal/camera.c` is part of the `xdg-desktop-portal` binary itself, which implements camera streaming over PipeWire and requests consent through an **Access** backend. Because `toren-portals.conf` maps `Access=gtk`, `xdg-desktop-portal` asks GTK for user camera consent and streams camera feeds directly via PipeWire. Flatpaks and sandboxed apps prompt for camera access and work out of the box.
- **Notifications.** With no notification daemon in the image, the shell hosts the
  notification server.

`xdg-desktop-portal-hyprland` implements GlobalShortcuts and InputCapture, though
`session/toren-portals.conf` deliberately omits `GlobalShortcuts` because the shell owns global
shortcuts directly.

### What the boot order and the permission store actually do

Two behaviours were only learned by watching the bus, and both are the kind that read as
misconfiguration when they are working as designed.

**The dispatcher never re-checks a backend.** At startup it builds its interface map from the
backends that own their bus names _at that moment_; a backend that registers later is never
added, and its interfaces simply do not exist for the whole session. The Hyprland backend
crash-loops for a few seconds while the compositor's IPC socket appears, so `portal/run` waits
— bounded — for the name the backend declares in `hyprland.portal` before starting the
dispatcher. That name is read from the `.portal` file at runtime, not spelled in the script:
the bus names are _not_ `org.freedesktop.impl.portal.<name>` by pattern. The Hyprland backend
owns `org.freedesktop.impl.portal.desktop.hyprland`, and an older draft of the wait-loop that
polled the pre-desktop form burned its whole budget every boot while protecting nothing. The
GTK backend is deliberately not waited for: no runit service supervises it, and the dispatcher
starts it on demand the first time a call needs it.

**A denied consent is remembered silently.** Before consulting a backend, the dispatcher asks
the permission store (`screenshot`/`screenshot`). When the Access dialog is denied, the
dispatcher writes that denial back — `SetPermission(table, create, id, app, permissions)` —
and every later request from the same app id is refused without a dialog. For callers the
dispatcher cannot identify, the app id is the empty string, so one denial from an
unidentifiable caller denies _all_ of them. The dialog is the desktop's consent flow and stays;
the store is per-user state, and clearing it (privacy settings, or `DeletePermission`) is what
a future settings surface must expose.

---

## Overlay and rollback

Toren's packages write **only** to `/usr/share/toren/` and `/etc/toren/`. Never to `~`. That single
rule is what makes rollback possible.

```
/usr/share/toren/                     the packaged base; replaced on update
/etc/toren/                           machine-level config; replaced on update
~/.config/toren/                      materialized base, user's copy
~/.config/toren/user_edits/           the user's overlay; wins at the mirrored path
~/.local/share/toren/plugins/         installed plugins
~/.local/state/toren/                 runtime state, revisions, snapshots
```

| Command                    | Does                                                                                                                                                                                                                                                |
| -------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `toren update`             | snapshot `~/.config` to git, pull the configured branch (`main` by default, or `dev-unstable` with `--unstable`) and apply it with `installation/apply-repo.sh` (everything the ISO installs from the repo, control binaries fetched or rebuilt, packages new in the manifest), update packages via `tpm` (falling back to `xbps-install -Su`), re-materialize base, repaint |
| `toren refresh`            | apply installed changes to the running session: re-sync user services, `hyprctl reload`, restart the shell and Toren's daemons (the last step of `toren update`)                                                                                    |
| `toren migrate`            | run the one-time fixes (`migrations/`) this machine and user have not run yet; `toren update` runs it after applying Toren (see `docs/migrations.md`)                                                                                               |
| `toren rollback`           | re-materialize the previous revision                                                                                                                                                                                                                |
| `toren snapshot`           | list system (Btrfs) snapshots with their date, reason and Toren commit, or take one; taken automatically before system updates and before package installs (`toren-pkg-add`)                                                                        |
| `toren enable` / `disable` | switch an optional service (docker, bluetooth, printing, ssh, libvirt, tailscale, fingerprint) on or off: package, runit link, group                                                                                                                |
| `toren channel set`        | pin what updates follow: `stable` (`main`, the default) or `unstable` (`dev-unstable`), in `/etc/toren/channel`, which updates keep                                                                                                                 |
| `toren firmware` / `clean` | firmware updates through fwupd; remove orphaned packages and the package cache                                                                                                                                                                      |
| `toren notify-updates`     | one check for the desktop notice (update available, reboot needed), run by the `toren-updates` user service every 6 hours                                                                                                                           |
| `toren bundle`             | curated app sets in one command (gaming, dev, editors, apps, creative, office), with a snapshot first                                                                                                                                               |
| `toren theme set`          | switch the desktop to a named look (`shell-desktop/toren/themes.json`)                                                                                                                                                                              |
| `toren kernel`             | list, set or remove Void Linux kernel series (`linux`, `linux-lts`, `linux-mainline`), update GRUB default, keep fallback entry, and verify NVIDIA DKMS headers                                                                                     |
| `toren hook`               | execute user extension scripts in `~/.config/toren/hooks/<event>/` (`pre-update`, `post-update`, `post-theme`, `post-login`), logged to `~/.local/state/toren/hooks.log`                                                                            |
| `toren share`              | send and receive files across Tailscale network via Taildrop with desktop notification into `~/Downloads`                                                                                                                                           |
| `toren manual`             | the user manual (`docs/manual`, installed at `/usr/share/doc/toren/manual`)                                                                                                                                                                         |
| `toren mirror`             | choose the Void mirror (`list`, `fastest`, `set`, `reset`), written to `/etc/xbps.d/00-toren-mirror.conf`, which updates keep. The installer runs `fastest`, and `toren-maintenance` runs it once more on the installed system as soon as it is online, unless a mirror was set by hand |
| `toren materialize <path>` | re-lay the base file, clobbering shipped content                                                                                                                                                                                                    |
| `toren reset <path>`       | drop one overlay file back to the base                                                                                                                                                                                                              |
| `toren doctor`             | report drift between base and overlay                                                                                                                                                                                                               |

A user override always wins at its mirrored path, and `toren update` can never clobber it.
This is the discipline that makes the rest of the system safe to automate.

---

## Settings

Settings live in two stores, and each has one writer.

**GSettings schemas** give typed values, validation, per-user scoping, atomic apply through
dconf, and `gsettings list-recursively` for introspection — which is exactly what a widget
catalogue needs.

- `org.toren.desktop` — desktop-level behaviour; the idle timeouts are the keys the running
  desktop reads
- `org.toren.shell` — the keys adoption imports into, among them the wallpaper paths and the
  favourites. The ported shell takes its look from `shell.json` instead, so every key of this
  schema is on the list of unread settings in `desktop/internal/hub`; `toren-wallpaper` reads
  the wallpaper paths once, to choose a fresh account's first wallpaper

`toren config set` is their only writer, and it validates a value against the key's type,
range and enum before it reaches dconf. Hand-editing dconf directly causes drift and
`toren doctor` reports it.

**`~/.config/toren/shell.json`** is the shell's look and desktop styling: the theme, icon theme,
font and size, dark mode flag, corner radius, gaps, bar style, dock position, interface scale,
and power mode.

The session and system daemons form a clear division of responsibility:

- **`toren-userd`** runs as the unprivileged user session daemon under `~/.config/service/toren-userd`.
  It watches `shell.json` for changes and writes GTK3 (`~/.config/gtk-3.0/settings.ini`), GTK4
  (`~/.config/gtk-4.0/settings.ini`), and `org.gnome.desktop.interface` GSettings (`gtk-theme`,
  `icon-theme`, `font-name`, `color-scheme`). It also forwards `sys_hardware` and `sys_power`
  requests to `toren-sysd`. It does not write `~/.config/kdeglobals`, Hyprland gaps/corners, or
  the power profile on unrelated config changes (`desktop/cmd/toren-userd/src/main.rs`).
- **`toren-sysd`** runs as the privileged root daemon under `/etc/sv/toren-sysd`, supervised by runit.
  It listens on the root Unix domain socket at `/run/toren/sysd.sock`. It handles `ping`,
  `hardware_scan`, and `set_power_profile` (CPU governor, EPP, ACPI platform profile, and TLP).
  It deliberately rejects package install/update requests, and does not handle battery charge
  thresholds or backlight writes (`desktop/cmd/toren-sysd/src/main.rs`).
- **`toren-shell daemon`** runs under `~/.config/service/torend` and streams real-time desktop
  telemetry (volume, network status, battery, Bluetooth, workspaces) to Quickshell over
  `$XDG_RUNTIME_DIR/toren-shell.sock`. In Toren Settings (`shell/hub/Hub.qml`), the old `tweaks`
  section is folded into `desktop-shell` (Appearance).

---

## The keybinding catalogue

The keybinds are a list of lines in the compositor's configuration, and they are also a
catalogue: `session/binds.json`, installed at `/usr/share/toren/session/binds.json`, with a
label and a category for every chord. The claim is the one the check exists to keep true:

> Every chord in the catalogue is bound in the compositor's configuration, every bind in the
> configuration is in the catalogue, and every call the configuration makes into the shell names
> a function the shell's `IpcHandler` defines.

A claim about two lists is only true if somebody compares them, and the comparison is
`toren doctor`'s. It reports a catalogue chord with no bind, a bind with no catalogue entry,
and a call to a function the shell does not have. All three are silent at run time: a keybind
that names a function the shell has not got runs, the command succeeds, and no launcher opens,
which is what a user reports as "the shortcut stopped working" and what nothing in the journal
explains.

The catalogue is read by the shell through `toren binds` rather than off the file, for the same
reason the settings catalogue is read through `toren config export`: a file read twice is read
by two pieces of code, and the two agree until the day one of them is changed. The Rust `toren`
CLI owns the format, and the shell asks it.

The compositor's configuration is not generated from the catalogue. Hyprland reads a plain
configuration file and understands no JSON, so that file has to stay a file, with its own
comma-separated syntax. The catalogue's spelling is the XKB one — `SUPER + SHIFT + {n}` — and
the two are folded together by the check rather than by anybody remembering to write them the
same way. The separator is the compositor's constraint and not a style choice.

---

## Runtime stack

### The shell

> **The shell draws the lock screen, and `hyprlock` is only the fallback.** The desktop
> shell owns a Quickshell `WlSessionLock` surface and authenticates through
> `Quickshell.Services.Pam`; the background is always one still picture, the current
> wallpaper (its recorded still when the wallpaper is a video) or a custom file. The
> standalone surface in `session/toren-lock/` draws the same still where no desktop shell is
> running, notably in Safe Mode.
>
> So the division is: **when** locking happens is `hypridle`'s, run by the user-level
> `toren-idle` runit service from `org.toren.desktop`'s `idle-*` keys, and `toren-shell lock`
> is the one command every trigger runs. It starts Toren Lock first — the default locker —
> then asks the running shell, then falls back to `hyprlock`.
> The login screen is separate and system-wide: `toren greeter wallpaper` copies one still
> picture to a path greetd's greeter can read before login, following the last used
> account's desktop wallpaper by default.

Quickshell is Void's package. `system/packages-void.yaml` lists `quickshell` and records
that Toren does not build its own: the archive build includes the Polkit, PAM, PipeWire,
Hyprland and screencopy integrations the shell needs. Toren's shell hosts the bar, dock,
launcher, popouts, widget catalogue, notification server, idle screen, quick settings
and status icons, and the Hub window as well, in one compositor-agnostic toolkit,
so that the desktop has one UI toolkit and one design system rather than two.

**The engine is the archive package; the surfaces are what Toren maintains.** Those are
two different statements, and the licence depends on the difference, so they are kept apart
here as well. The engine is Quickshell: Void's binary, shipped unmodified,
**LGPL-3.0-only**. The surfaces are the QML — some of it Toren's own, a ported tree from
the prior project (**GPL-3.0**, with the MIT portions [`NOTICE.md`](../NOTICE.md) records) and
inherited code under **GPL-3.0**. The composed shell is GPL-3.0. See
[the desktops' inherited code](#the-desktops-inherited-code), and
[`LICENSING.md`](../LICENSING.md) for the obligations.

Toren does not compile Quickshell, and it no longer compiles the terminal either — see
[terminal: Ghostty](#terminal-ghostty). The Rust tools (`toren`, `toren-shell`, `toren-sysd`,
and the other control binaries) are Toren's own programs. The Hyprland stack is a separate build, because Void's repository
has no Hyprland package; see
[where Hyprland comes from](#window-switching-is-the-shells-job-here-not-hyprlands).

**"There is no vendored blob" was true of the engine and false of the shell.** Several
hundred files under `shell/modules/` and `shell/services/` (and most of `shell-desktop/`)
are inherited GPL-3.0 code. Toren maintains them as its own source; they are not a binary,
so they do not change the base-layer rule, which is about what Toren compiles.

**`toren-shell` is the daemon; the user service `torend` starts it as `toren-shell daemon`.**
Two things in this project were called `toren-shell`, and they were not the same thing, which
is the kind of collision that produces a bug report rather than a fix. The name now belongs
to the shell's Rust daemon. `/usr/bin/toren-shell` is that binary: `~/.config/service/torend`
runs `toren-shell daemon`, and every other `toren-shell <verb>` (`lock`, `hub open`,
`reload`, `icons`) is a client that sends one line to it. The default shell directory is
`/usr/share/toren/shell-desktop/`, read by `quickshell -p /usr/share/toren/shell-desktop`
from `system/runit/user-services/quickshell/run`; it is the only desktop shell. So `toren-shell`
serves the shell's state and Quickshell is the engine that draws it. The Void manifest
(`system/packages-void.yaml`) lists only repository packages, and `system/verify-packages.py`
checks every one of them resolves in the configured XBPS repositories.

The wire protocol the daemon speaks keeps the name `toren-shell/1`, after the shell it
serves rather than after the process that implements it. A protocol name that changed with
its implementation would break every client that had already learned it, and the shell is
the thing that will still be there when the daemon is replaced. Its framing is the topic
stream and the `call` protocol over `$XDG_RUNTIME_DIR/toren-shell.sock`;
[`shell-daemon.md`](shell-daemon.md) says how it runs.

The test matrix question stays open — see [open questions](#open-questions). A new Quickshell
release is a new archive package to put through every kernel and every Hyprland in the
matrix. The QML on top is Toren's own code and moves only when Toren changes it.

### Terminal: Ghostty

Client-side rendered on the GPU, with its own renderer rather than a VTE text grid, so it costs
far less than a GTK terminal. It is the most capable terminal in the stack, and it is the one
thing here Toren is willing to give up currency for, because the terminal is the surface every
developer looks at all day and a version behind is a far smaller cost than a permanent build.

Four places declare it the default, and all four must be set or the desktop is inconsistent:

1. **Toren's shell** — the terminal-launcher setting the bar button calls
2. **`gsettings set org.gnome.desktop.default-applications.terminal exec ghostty`** — so the
   file manager's "Open in Terminal" and GTK dialogs use it
3. **`xbps-alternatives`** on `/usr/bin/x-terminal-emulator`, registered under the standard
   `x-terminal-emulator` alternative group — for applications that hardcode the default terminal path.
   Ghostty is registered cleanly as the terminal emulator alternative so any tool querying the system
   default launches Ghostty.
4. **Ghostty's zsh shell integration**, sourced from `~/.zshrc` — prompt marking via OSC 133,
   which is what the pager integration and starship's own status reporting depend on

**Packaging consequence, stated plainly:** Ghostty is carried by Void's official XBPS package
repository. Toren installs that package as-is. It does not build Ghostty, does not pin an out-of-tree
source tag, and does not own a rebuild. `toren-terminal` is a configuration package, not a custom binary build.

This is the decision that most distinguishes Toren from a typical "I compile my dotfiles" setup,
and it is worth stating as a trade rather than a virtue. Toren gives up a current terminal. It
buys back every cost a source pin accrues: no build dependencies to carry and verify on each
rebase, no breakage when Ghostty's shader or SIMD dependencies move, no source tag to resolve
when upstream tags, and no `toren-terminal` release to ship when Ghostty patches a release. A
version behind is a gap the user can see and the archive can close. A build is a liability that
compounds every release cycle and needs a maintainer forever. The gap is the cheaper one, and
the terminal is not the surface that decides whether this desktop is usable.

**The base version is not set by the terminal.** Ghostty's own version policy is _"minimum
GTK/Adwaita in the most recent LTS at the time of a minor release."_ A distribution that built
Ghostty would adopt that policy and inherit a hard constraint: Ghostty 1.2.x needs GTK 4.14 and
Adwaita 1.5, 1.1.x needs GTK 4.8 and Adwaita 1.2, so moving the base would move Ghostty's floor
in the same release and `base.release` would stop being a free parameter. Toren does not build
it, so it does not adopt that policy, and the floor belongs to the archive. `base.release` is
chosen for hardware reach and nothing else constrains it.

**No build dependencies, because there is no build.** Toren used to carry Ghostty's build
requirements explicitly. That list is gone, and its absence is the record of the decision
rather than an omission. This is also why the terminal is no longer an entry in the
manifest's `toren_built:` key: a package the base layer carries is installed, not rebuilt.
See [the rejected options](#rejected-and-why).

What Ghostty brings that a stock terminal does not, and why it is the terminal:

|                             |                                                                                                                                             |
| --------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| GPU rendering               | The whole grid is drawn client-side, so scrollback and redraw stay cheap on a Wayland session                                               |
| Shell integration           | OSC 133 prompt marking, hyperlink handling, clickable paths                                                                                 |
| Tab and split configuration | Tabs and splits configured declaratively, per config rather than per menu                                                                   |
| `ghostty +…` CLI            | `ghostty +show-config`, `ghostty +list-fonts`, `ghostty +version` — the config is inspectable and scriptable rather than a GUI-only surface |
| Single config file          | `~/.config/ghostty/config`, which sits under Toren's overlay like everything else, so `toren update` cannot clobber it                      |

Default font: **JetBrains Mono** — for the terminal's own text. A Nerd Font variant is
bundled in `shell/assets/fonts/` for the devicon and powerline glyphs the shell's dock and
status area want.

### User shell: zsh

zsh is the shell, starship is the prompt, and Ghostty is where they meet.

- zsh is the login shell; Ghostty's `command` setting points at it explicitly so the session
  does not depend on what `$SHELL` happens to say
- Ghostty's zsh integration is sourced from `~/.zshrc`, guarded so a non-Ghostty terminal does
  not error on the missing file
- `starship` renders the prompt; its configuration lives under Toren's overlay like everything
  else, so `toren update` cannot clobber it
- `fish` is not listed in `system/packages-void.yaml`
- blesh does not ship, and this is a decision rather than an omission. It is absent from every
  component of the base layer, and it belongs with `fnm` and `uv` in the setup step's offer: an
  alternative shell is something a user asks for at setup, not something every machine carries
  (`mise` is listed in `system/packages-void.yaml`). See
  the manifest's `terminal-and-shell` group, which is the authority.

Toren's overlay model gives the shell the same protection as the rest of the desktop: a change
to `~/.zshrc` is a user's change and survives every update.

### Languages

`system/packages-void.yaml` ships the tools needed to build Toren's control binaries and run scripts:
`cargo`, `gcc`, `make`, `cmake`, `pkg-config`, `dbus-devel`, `gdk-pixbuf-devel`, `zlib-devel`,
`python3`, `python3-yaml`, `git`, `github-cli`, and `mise` (for per-project language versions).
`rustup`, `nodejs`, `npm`, `fnm`, `uv`, `python3-venv`, `python3-devel`, `cargo-edit`, `just`,
`sccache`, `mold`, and `cargo-nextest` are not listed in `system/packages-void.yaml`.

---

## The desktops' inherited code

Much of `shell-desktop/` and of Toren's shell (`shell/modules/`, `shell/services/`) began as
a fork of another Quickshell configuration. It is Toren's code now: changed here directly,
reviewed and tested like the rest of the repository, and nothing is pulled from upstream.
[`LICENSING.md`](../LICENSING.md#code-toren-inherited) carries the licence notice it needs.

Points worth knowing before changing it:

- **The theme comes through three files.** `Appearance.qml` (colours, rounding, spacing,
  motion), `Config.qml` (the options every component reads as `Config.options.*`) and
  `GlobalStates.qml` (shared flags) are Toren's: change a look or a default there rather than
  in each component.
- **Some code is in the tree but not used.** The AI assistant, the booru image browser, the
  translation and vision services and the left sidebar are not loaded by Toren's panel list
  (`panelFamilies/DesktopFamily.qml`). They can be deleted when convenient.
- **Hyprland commands** go through `toren/HyprDispatch.qml`, which writes Hyprland 0.57's Lua
  dispatchers.
- CI loads both desktops and the settings window with Quickshell (`tests/contract/load.sh`),
  so a QML error in any of them fails the build.

## Hardware strategy

This is the largest subsystem and the one that decides whether Toren is usable by anyone but
its author.

### Support tiers

Defined in [`../system/hardware/tiers.yaml`](../system/hardware/tiers.yaml). Tier 1 verified,
tier 2 community confirmed, tier 3 best effort. Every machine falls into exactly one, and the
tier is determined by whether a profile exists, not by marketing.

### The profile database

`toren-machines` is a database of verified machine profiles in this repository. Nobody can test
every laptop, but every user can test one:

1. A machine boots successfully
2. `toren hardware report` emits a candidate profile
3. The contributor attaches it to a pull request
4. Merged profiles ship in the next ISO and are selected automatically at install time

This turns an unbounded hardware problem into a union of working setups that grows without
anyone owning a hardware lab. It is the highest-leverage mechanism in Toren.

### Kernel fleet

A single kernel cannot support both old drivers and new silicon. Toren pins a fleet:

- **upstream generic** — the baseline, always boots
- **HWE** — recent hardware enablement, backported continuously
- **OEM/vendor** — only where a profile demands it

`linux-headers` ships for every one, because DKMS is unavoidable for parts of the laptop
market.

### The hard list

Every item here is a real support ticket someone will file:

| Area           | Requirement                                                                                                                                                                                                                |
| -------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| GPU            | `nvidia-open` vs proprietary vs nouveau, pinned per kernel; Intel `xe`/`i915`; AMD `amdgpu`; PRIME hybrid mux; vendor mux tools (`supergfxctl`, `envy`, `asusctl`)                                                         |
| WiFi           | `iwlwifi`, broadcom `brcmfmac` with non-free fallback, Realtek `rtl8xx8` → DKMS `rtl8821ce`, `mt76`, `ath10k`/`ath11k`                                                                                                     |
| Firmware       | `linux-firmware` plus per-vendor `linux-firmware-<vendor>` packages, and `sof-firmware`. There is no `non-free-firmware` component on this base layer, and neither `firmware-nonfree` nor `linux-firmware-nonfree` exists. |
| Microcode      | `intel-ucode`, `linux-firmware-amd`. Both already hook into the initramfs, so no extra work is needed — only the correct names.                                                                                            |
| Audio          | pipewire + wireplumber, SOF firmware, Realtek codec quirks                                                                                                                                                                 |
| Suspend/resume | the most-reported laptop bug class; hybrid graphics makes it worse                                                                                                                                                         |
| Fingerprint    | `fprintd` + libfprint, with goodix quirks                                                                                                                                                                                  |
| Displays       | `ddcutil` for external-monitor brightness, docks, multi-GPU output routing                                                                                                                                                 |
| Handhelds      | Steam Deck, ROG Ally, Legion Go — gamescope session, gyro, controller mapping                                                                                                                                              |
| Secure Boot    | shim + MOK, signed. Non-optional or nothing installs on a locked laptop. **Not implemented yet** — see [`system-services.md`](system-services.md#secure-boot)                                                              |

**The prior project's machine tuning is deliberately not ported.** The desktop was ported from a distribution
that tunes each machine under its own `system/hardware/` — udev rules, NetworkManager and
Bluetooth settings, GPU and power setup. None of it came across. Machine-specific tuning is the
hardware profile system's job, and the base-layer boundary forbids a package writing those
paths. Whether some of it should return as profile content is an open question for the user; see
[open questions](#open-questions).

### The offline problem

A laptop whose WiFi needs an unloaded driver cannot fetch that driver over the network it does
not have. This is why every Linux ISO hits the same wall. Toren's answer is a broad firmware
rescue bundle on the ISO plus `toren-firmware load` from a USB stick. Unglamorous, and the
difference between "installs on my laptop" and "installs on most laptops".

---

## Firmware and free software

Toren is free software. It cannot honestly claim to be free of proprietary code _on disk_, and
the difference matters, so state it precisely.

**The distribution level.** Toren's own code is GPL-3.0 and Toren's own XBPS repository
contains nothing but free software. That claim is clean, verifiable with `xbps-query`, and
true.

**The image level.** A specific machine's firmware is a separate question. Most of
`linux-firmware` is free — Intel WiFi, AMD GPU, much of MediaTek, Atheros. But NVIDIA's GSP
firmware, Broadcom's full-FMAC blob, some Realtek NVMe and WiFi firmware, and several audio
codec firmwares are proprietary binaries. Those laptops do not have a free driver to fall
back on. An image without them may not bring up networking or graphics at all.

So the honest formulation is:

> Toren's code and Toren's repository are free software. Some hardware requires proprietary
> firmware, which Toren does not redistribute — it installs the base layer's own
> `linux-firmware-*` packages, where the redistributor already holds the rights.

Note what the base layer actually offers: there is **no `non-free-firmware` component**, and
neither `firmware-nonfree` nor `linux-firmware-nonfree` exists. Firmware arrives as the
`linux-firmware` metapackage, per-vendor `linux-firmware-<vendor>` packages, and
`sof-firmware`. Most of that is free software — Intel WiFi, AMD GPU, much of MediaTek,
Atheros — and some of it is not.

Three consequences, all deliberate:

1. **Toren references, it does not repackage.** The installer pulls the base layer's
   `linux-firmware-<vendor>` packages rather than carrying firmware in a Toren package. This
   keeps Toren's repository entirely free software and stops Toren taking on a redistribution it
   has no right to.
2. **A hardware profile declares what it needs.** `firmware:` in a profile names _packages_.
   That is the same mechanism a community profile already uses for its driver list, and it is
   why per-machine declaration scales — see [the hard list](#the-hard-list).
3. **Nothing claims FSF eligibility.** Toren does not describe itself as a fully free
   distribution, and no Toren ISO should be labelled that way. `firmware-reporter` would say
   otherwise within minutes of someone checking.

### The ISO question

An ISO is where this becomes concrete, and it is genuinely unresolved. One image that bakes
in firmware is maximally convenient and maximally dishonest. One image that refuses firmware
is honest and fails to bring up WiFi on a lot of laptops. Two images — one with firmware, one
without — is the honest compromise and costs one extra build target.

This is tracked as an open question below rather than decided here, because it is a
distributional judgement rather than a technical one, and it should be made deliberately
rather than inherited from a draft.

---

## ISO and installer

- **void-mklive** (`installation/build-iso-void.sh`) as the ISO builder. Declarative,
  reproducible, and it ships in Void Linux. It produces a hybrid ISO that boots from
  both BIOS and UEFI.
- **`toren install`** (`installation/toren-installer.sh`) as the installer UI. A guided
  graphical installer that partitions the disk, installs the rootfs, and writes the
  `fstab` in the new root.
- **GRUB EFI** as the boot chain, on a separate ESP with its own `/boot`. The installer
  runs `grub-install` and `grub-mkconfig`. Secure Boot is not supported yet: no shim or MOK
  enrolment is set up, so firmware Secure Boot must be disabled (see
  [`system-services.md`](system-services.md#secure-boot)).

Package flow is an XBPS first-party repository (`packaging/xbps/build-repo.sh`:
`xbps-create` + `xbps-rindex`), signed when `XBPS_SIGNING_KEY` is set.
`.github/workflows/xbps-repo.yml` publishes only signed repositories. Releases are published
with signed checksums.

---

## Performance plan

Toren ships a deliberately small daemon set, which makes the performance work subtractive rather
than desperate. In rough order of payoff:

1. Ship only what the base layer provides that Toren actually uses — every extra package is
   boot time and memory
2. `tracker3`, `gnome-software`, `packagekit` autoupdate, `apport`, `whoopsie` — the
   image should not contain a software centre
3. `zramen` for swap compression
4. Wayland-forcing environment in `/etc/environment`; `GSK_RENDERER=gl` only if GTK apps are
   slow, since forcing GL is a trade, not a free win
5. Trim the initramfs (Void's dracut integration, not initramfs-tools — keep the base layer's, tune it)
6. runit service profile, `socklog` / `svlogd` limits, early-microcode
7. ~~Prelinking~~ — **removed, not deferred.** The `prelink` package does not exist in this
   base layer. Upstream has been frozen for over a
   decade, it ships no `postinst`, and it is fundamentally incompatible with ASLR. There is
   nothing to measure because there is nothing to install.

Measure before claiming a win. `toren benchmark` should record idle RSS, boot time and CPU so
regressions are visible rather than anecdotal.

---

## What draws the login screen

The greeter runs before any user session exists, so neither Hyprland nor XWayland is available
to it. It is settled: **greetd owns the VT, and a kiosk Weston hosts Toren's Quickshell
surface.**

The chain, in the order it happens at login:

| Stage                        | Who                     | What                                                                                                                                        |
| ---------------------------- | ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| greetd starts                | runit                   | `/etc/sv/greetd/run` runs `greetd` on `vt = 7`, leaving tty1..tty6 as recovery consoles                                                     |
| Something holds the DRM card | Toren's greeter wrapper | kiosk Weston (`shell=kiosk-shell.so`), at the first connected output's first mode so the login screen matches a high-refresh session instead of the EDID-preferred 60Hz |
| Login form is drawn          | Toren                   | Weston's `--` runs `quickshell -p /usr/share/toren/greeter/shell.qml` as `_greeter`; kiosk-shell has no `command=` option |
| Authentication               | the base layer          | PAM, in the `greetd` service. The image build appends `pam_turnstile.so` and `pam_elogind.so` to `/etc/pam.d/system-login`. Toren does not replace greetd's PAM service. |
| Session starts               | `toren-session`         | greetd starts the selected desktop's `Exec=` argv, and `hyprland.lua` when Hyprland is 0.57 or newer, otherwise `hyprland.conf`. Hyprland's `exec-once` runs `toren-activate`, which starts `toren-user-services`. |

**Why greetd and a Toren surface.** greetd is a daemon and a protocol, not a greeter: it owns
the VT, speaks PAM, and starts whatever `default_session` command it is given. That leaves the
login form entirely to Toren, drawn with the same toolkit as the desktop, instead of a theme
loaded by a second Qt plugin under a display manager's own QML API. It also gives encrypted
installs a native one-shot autologin — `[initial_session]` and greetd's `/run/greetd.run` —
rather than an SDDM `Relogin=false` arrangement. The surface still needs a compositor, because
there is no session to borrow one from, and a kiosk Weston is one process that starts at login
and exits when the session does.

greetd's socket protocol is length-prefixed JSON. QML's socket types are text-only, so
`toren greeter ipc` frames and unframes the bytes and leaves the conversation to
`session/greeter/shell.qml`; the helper has no protocol knowledge to keep in step. The form in
`Main.qml` is plain QtQuick, so `qmltestrunner` can drive it without greetd, Weston, or a
display.

### The icon font

`system/packages-void.yaml` (`fonts-and-icons`) installs `font-awesome`, `font-awesome6`,
`font-material-design-icons-ttf`, and `nerd-fonts-symbols-ttf`, along with `font-inter`,
`dejavu-fonts-ttf`, and Noto fonts. `fonts-powerline` is not in the manifest.

Earlier drafts described a single `shell/Ui/Singletons/Icons.qml` map holding Font Awesome 4.7
and Powerline escapes with a check forbidding other glyphs. That file is not present in the
current tree. The inherited `shell-desktop/` components use Material Symbols ligature names
through `MaterialSymbol`, and `system/packages-void.yaml` carries
`font-material-design-icons-ttf` alongside Font Awesome and `nerd-fonts-symbols-ttf`.

**Why Weston and not the Xorg server.** The obvious alternative was keeping `xorg-server` in the
image purely so the greeter could draw on it. That keeps a display server Toren otherwise has
no use for, adds an X11 login path whose failure modes nobody would be watching, and means the
login screen renders through XWayland-era code. A kiosk Weston costs one process at login and
nothing afterwards. `modetest` reads each connector's modes without holding DRM master, so it
runs before Weston takes the card; any uncertainty — no `modetest`, nothing connected, an empty
parse — falls back to plain Weston, so **the greeter always comes up.**

This is a working answer, not a theory, and the reason it is closed rather than open is
technical rather than rhetorical. greetd needs a compositor to hold the login surface, the
base layer carries one, and the only question left was who hosts it. A kiosk Weston is a
process that starts at login and exits at logout, it needs no session, and it lets the login
surface be drawn by the same toolkit the desktop is drawn by. Toren's copy must be its own —
a `toren-greeter` wrapper and a Toren-drawn login surface, under
`/etc/greetd/config.toml` — because a shipped file is never edited in place.

---

## The mark

<p align="center">
  <img src="../public/toren-logo.svg" alt="Toren Linux" width="150">
</p>

_Ten_ is heaven, the highest point of the sky. An toren is that same point. The
mark and the name say one thing, and they say it about the architecture as much as about the
project: this is the top of the stack, and it sits above everything it is built on.

| File                            | Use                          |
| ------------------------------- | ---------------------------- |
| `public/toren-logo.svg`         | Black, for light backgrounds |
| `public/toren-logo-on-dark.svg` | White, for dark backgrounds  |

Both are the same drawing. That is enforced, not assumed: `ci.yml` fails if the two files'
path geometry differs by a single character or if they differ by anything other than fill
colour. A logo that has a light variant and a dark variant of two different shapes is two
logos, and only one of them was reviewed.

The paths were traced from the original 500x500 raster at the 50% alpha line, with the
crossings located to sub-pixel precision by bilinear interpolation, simplified with
Douglas-Peucker and fitted with adaptive cubic Beziers. The result agrees with the source
within 27 pixels of 250,000 — 0.011% of the canvas, 0.06% of the inked area — and that is
checked by re-rasterising the SVG and comparing it to the original rather than by asserting
it. A codepoint or a contour invented from memory is a logo nobody looked at, and every other
number in this document was earned by measuring something; this one is no different.

The mark is drawn nowhere it is installed as a raster. Anything that needs it at runtime reads
the SVG.

**Logo Variant Enforcement:**

- `public/toren-logo-on-dark.svg` (pure white `#ffffff`) is used exclusively across all dark desktop surfaces, the Toren Settings Hub masthead, page eyebrows, bar modules, and the fallback brand mark seal.
- Coloured and red logo variants are prohibited throughout the system to preserve Toren's strict monochrome design system.
- `public/toren-logo.svg` (black `#000000`) is reserved strictly for light-on-white printable or light canvas exports.

---

## Typography

Toren specifies a strict, modern typographic hierarchy configured through fontconfig (`/etc/fonts/local.conf` and `/etc/fonts/fonts.conf`) and QML font tokens (`Tokens.qml`):

| Role                     | Font Family               | Purpose                                                        |
| ------------------------ | ------------------------- | -------------------------------------------------------------- |
| **Display / Headings**   | `Space Grotesk`           | Default `display` and `ui` token in `shell/Ui/Singletons/Tokens.qml` |
| **User Interface**       | `Inter`                   | Overridden by `shell/hub/HubWindow.qml` (or user `fontFamily`), and preferred in fontconfig |
| **Monospace / Terminal** | `JetBrainsMono Nerd Font` | Ghostty terminal, CLI output, code listings, telemetry readout |

Fontconfig explicitly prefers `Inter` and `Space Grotesk` for `sans-serif`/`sans`, and `JetBrainsMono Nerd Font` for `monospace`, avoiding legacy fallbacks to DejaVu.

## Writing a backlight

The sidebar needs to dim the screen, and a user who is not in the `video` group cannot write
the panel's backlight.

`/sys/class/backlight/*/brightness` is `root:video`, mode `0664` (measured on the development
laptop: `-rw-rw-r-- 1 root video`), and `brightnessctl` fails with
`Can't modify brightness: Permission denied` for every user outside `video` without
logind support. Reading works unprivileged, writing does not.

**This is settled, and the answer is a fallback chain:**
`toren brightness` uses `default_chain()` in `desktop/internal/backlight/src/set.rs`:
1. `elogind` (`org.freedesktop.login1.Session.SetBrightness(subsystem, name, value)`), which writes
   as root for the owner of the active session without joining `video`.
2. `brightnessctl`, when installed.
3. Direct sysfs write, only when writable by the current user.
4. `ddcutil`, for external DDC/CI monitors only.

`toren-sysd` does not write `/sys/class/backlight`. The keys, the daemon, and the sliders call
`toren-cmd-brightness`, which runs `toren brightness set`. See [`hardware-keys.md`](hardware-keys.md).

## Window switching is the shell's job here, not Hyprland's

`session.md` puts the window switcher with the compositor's own bindings. It is
recorded there as an exception now, and this is why.

Hyprland has nothing to bind to. Across the releases checked for this (`v0.53.3`,
`v0.54.3`, `v0.56.2` and `main`), there is no `tab` bind in any shipped default
config and no compositor-internal Tab handling, and the official plugins
repository ships four plugins, none of them a switcher. The built-in `cycleNext`
walks `m_state.windows()` — layout order, active workspace only. That is neither
most-recently-used nor cross-workspace.

Hyprland _has_ the capability: `CWindowQuery::cycleHistory` walks
`windowTracker()->fullHistory()` with the floating and fullscreen filters, in
both directions, and is correct. It has zero call sites in every version checked.
So this is a capability upstream built and did not wire up, and the shell supplies
the wiring rather than the algorithm.

Two version facts, both load-bearing and both verified against the archive rather
than assumed:

| Fact                                          | Consequence                                                                                                                                                                                                          |
| --------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Installed Hyprland is 0.57 or newer | `session/toren-session` selects `/usr/share/toren/hyprland/hyprland.lua` when `Hyprland --version` is 0.57 or newer and that file exists, and `hyprland.conf` otherwise. Lua dispatch is `hl.dispatch({window=…})`. The hyprlang `bind =` file is the fallback for an older binary. |
| `focusHistoryID` is a rank, not a timestamp   | Snapshot the list once on open. Focusing a window mutates the id immediately, so re-querying per keypress makes this press change what the next press means                                                          |

> **Where Hyprland comes from.** Void's own repository has no Hyprland package.
> Toren builds the stack (Hyprland 0.57 and its libraries) on the `Toren` branch of
> `Toren-Linux/void-packages` and publishes it as a second signed repository,
> `https://toren-linux.github.io/void-packages/current`, after checking the new Hyprland
> parses Toren's `hyprland.lua`. The ISO installs it from there
> (`installation/build-iso-void.sh`), and machines update it with everything else
> (`docs/package-repo.md`).

`focusHistoryID` is also inverted relative to intuition, and this is the single
easiest thing to get wrong in the whole feature. Hyprland's history vector is
ordered oldest to newest (`WindowHistoryTracker.hpp`: _old -> new, .front() is
oldest_) and the id is computed as `size - index - 1`, so the window you were
just in is `0` and **lower is more recent**. Sorting descending — the obvious
thing — is least-recently-used, and looks correct until you press it twice. `-1`
means never focused and is pushed to the end rather than the front.

**The keys.** Alt+Tab is the switcher: a press moves to the next window and focuses it,
Alt+Shift+Tab walks the list the other way, and the release closes it through `bindr`, with
the card kept up for 450 ms after the last press. Super+Tab is not the switcher; it opens the
workspace overview
(`session/hyprland/binds.conf`). The switcher used to sit on Super+Tab and close on `bindl`,
and `l` is Hyprland's _locked_ flag and not "release", so the card opened and closed on the
same press ([the journal](journal/2026-10-23.md)).

## Why the shell subscribes to a daemon

`toren state` probes five command-line tools and the sidebar redraws from its JSON.
Every other widget in the shell reads a Quickshell service singleton instead —
`PulseAudio.sinks` in `Widgets/Volume.qml`, `NetworkManager.status` in
`Widgets/Network.qml`, `Hyprland.workspaces` in `Widgets/Workspaces.qml`. Those are
event-driven and they push changes; this pulled and re-ran five subprocesses every
two seconds.

It does not any more. The daemon is `toren-shell daemon`, run under `~/.config/service/torend`: a streaming
Rust daemon that speaks `toren-shell/1` — line-framed JSON over a Unix socket at
`$XDG_RUNTIME_DIR/toren-shell.sock` — and the shell subscribes to the topics it publishes.
The daemon runs its collectors on a schedule it owns and pushes a frame when something
changes. The live shell no longer polls: the two-second timer was in the old sidebar
(`shell/Sidebar.qml`), which went with Toren's own shell in `acca0f6`.

The argument underneath the change is the one that was already true and is still true:

1. **The parsing is the part that is hard, and it is tested.** `wpctl` reports a
   volume of `1.53` and does not clamp it. `nmcli -g` escapes a literal colon as
   `\:` and a bluetooth device's MAC comes back as `CC\:42\:10\:65\:BE\:FB`.
   `bluetoothctl` exits 0 while printing an error, and blocks forever when
   `bluetoothd` is down. Those are tests over real captured output, and they
   would have to be written again against an unverified API.
2. **The parsing stays in Rust.** A daemon is not a licence to move the parsers into QML. The
   collectors and their fixtures are the daemon's, and the shell reads a frame rather than
   interpreting a tool's output.
3. **`toren state` survives as a CLI.** It is a command, it is useful at a terminal, in a
   script, and to anything that is not Quickshell. It still probes its five tools through
   `desktop/internal/desktopstate`, which the daemon does not use.

What should not happen is the other migration — hand-written QML parsing to avoid running a
tested binary, in either direction. The daemon is where the tested code lives; the shell is
where the document is drawn.

## Open questions

| Question                            | Why it matters                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| ----------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ~~**What draws the login screen**~~ | **Settled** — greetd, with a Weston kiosk compositor hosting Toren's Quickshell login surface. Written up in [what draws the login screen](#what-draws-the-login-screen).                                                                                                                                                                                                                                                                                                                                                                                                           |
| ~~**The Secret portal**~~           | **Settled** — `gnome-keyring`, named for Secret in `session/toren-portals.conf`. Password storage works in Flatpaks. `xdg-desktop-portal-lxqt` is also listed in `system/packages-void.yaml`. See [the portal seam](#the-portal-seam). |
| ~~**The Camera portal**~~           | **Settled** — and not the way it looked. No backend implements `org.freedesktop.portal.Camera`, which reads as "nobody wrote one". But Camera is not a backend interface: `desktop-portal/camera.c` is part of the `xdg-desktop-portal` binary, which implements it over PipeWire and asks an **Access** backend for consent first. Access was falling to `[default] use=hyprland`, and Hyprland does not implement Access, so the dispatcher's own Camera portal could never obtain consent. Naming `Access` → `gtk` is the whole fix. See [the portal seam](#the-portal-seam). |
| ~~**The icon font**~~               | **Settled** — `system/packages-void.yaml` installs `font-awesome`, `font-awesome6`, `font-material-design-icons-ttf`, and `nerd-fonts-symbols-ttf` (`fonts-powerline` is not in the manifest). See the `fonts-and-icons` group in [`system/packages-void.yaml`](../system/packages-void.yaml). |
| Repository hosting                  | Toren's XBPS repository and ISO hosting need a home. GitHub Pages serves static files; a package repo wants object storage.                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| ~~**Plugin mechanism**~~            | **Settled** — a plugin is a folder with a `manifest.json`, a `service/Main.qml` for the logic and a `content/Widget.qml` for the one view, drawn through the `qs.PluginKit` kit. `toren plugin new`, `audit`, `install`, `enable`, `disable`, `remove` and `list` scaffold, check and place it, the plugin runtime in `shell/plugins/` loads it, and it lives in `~/.local/share/toren/plugins/`. See [`plugins.md`](plugins.md). A package index for plugins is not built.                                                                                                      |
| Hardware report scope               | What `toren hardware report` captures, and how aggressively it strips PII before emitting.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| The prior project's hardware tuning | Toren ports none of the per-machine tuning (udev, NetworkManager, Bluetooth, GPU, power) that the desktop it was ported from ships under `system/hardware/`; the hardware profiles own that job. Whether some of it should return as profile content is the user's decision. See [the hard list](#the-hard-list).                                                                                                                                                                                                                                                                |
| ISO firmware policy                 | Whether one ISO carries firmware or firmware is fetched at install time. See [firmware and free software](#firmware-and-free-software).                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| Test matrix                         | Which Hyprland, Quickshell and kernel versions CI must pass before a release.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
