# Security policy

Toren ships a signed XBPS repository, an ISO whose checksums are minisign-signed when a
signing key is configured (`SHA256SUMS.sig`, see `.github/workflows/release.yml`), an
installer that partitions a disk, an updater that runs as root, and a set of privileged
helpers that materialise files into system directories. A Linux distribution's attack surface is dominated by the code that runs before
anyone gets to log in. Report accordingly.

## Reporting a vulnerability

**Do not open a public issue, and do not open a pull request.** A public report gives an
attacker a development timeline.

Send it to **security@torenlinux.dev** — `conduct@torenlinux.dev` if the issue is about a person rather
than a machine.

Include:

- The Toren version or the commit you tested, and the ISO it was installed from (Toren is
  built on Void Linux, a rolling release; the ISO is named
  `toren-linux-<version>-x86_64.iso`, so the version or commit tells the base layer apart).
- The reproduction steps, ideally minimal.
- What the impact is: local privilege escalation, arbitrary file write as root, signature
  bypass, silent rollback past a security fix, information disclosure.
- Whether it requires physical access, a malicious repository, or a malicious profile.

Expect an acknowledgement. We will confirm when the report is triaged, when a fix exists,
and when a release carries it. Reporters are credited in the fix unless they ask not to be.

Good-faith reports that turn out to be non-issues are not held against the reporter.

## What counts as a security issue in a distribution

Ordinary bugs go in the issue forms. These are the ones that belong here, because they let
something happen that the user's consent does not cover.

### The updater and rollback

`toren update` updates system packages as root via `tpm update -y --from void --no-snapshot`
(falling back to `xbps-install -Su -y` if `tpm` is missing or older and exits with 2), then fetches Toren code from its selected branch — `main` by default, or
`dev-unstable` with `--unstable` or the unstable channel — taking the newest commit whose CI
passed on the official repository, applies it with `installation/apply-repo.sh`, and
re-materialises the base and overlay. `toren rollback` by default (`--config`) reverts the
`~/.config` overlay to a previous revision; with `--system` it restores a Btrfs root snapshot.

- An unprivileged path from a user-writable location into the base or the overlay.
- A signature check that can be skipped, bypassed by a partial failure, or satisfied by a
  repository that is not Toren's.
- `toren rollback` restoring a state that silently drops a security fix, or losing an overlay
  file in a way the user is not told about.
- A revision or snapshot of `~/.config` (held under `~/.local/state/toren/`) written somewhere
  an unprivileged local process can read or modify it.

### Signature and keyring handling

- The signed XBPS repositories listed in `system/xbps.d/toren.conf` — Toren's own at
  `https://mohitjoer.github.io/Toren-Linux/current` and the Hyprland stack at
  `https://toren-linux.github.io/void-packages/current`. Toren's own is built and signed by
  `packaging/xbps/build-repo.sh` and published from `dev-unstable` only after CI passes, via
  `.github/workflows/xbps-repo.yml`; an unsigned repository is never published. The signing
  keyring lives in `system/xbps-keys/`: expiry, rotation.
- ISO and checksum verification, including the failure path when a checksum does not match.
  The checksums are minisign-signed only when a signing key is configured
  (`SHA256SUMS.sig` in `.github/workflows/release.yml`); an unsigned-checksum release must
  not be presented as verified.
- Secure Boot is not supported yet: the ISO and installed systems boot through an unsigned
  GRUB, with no shim or MOK enrolment set up (see
  [`docs/system-services.md`](docs/system-services.md#secure-boot)). Any future signed-boot
  or MOK enrolment step that can be skipped or downgraded is in scope when it lands.
- Firmware selected at install time: which `linux-firmware-*` packages (see
  `system/packages-void.yaml`) a profile or the installer picks, source selection, signature
  or checksum verification, and the path that picks it.

### Privileged helpers

Anything running as root or through a privileged daemon. `toren update`,
`toren rollback --system`, `toren firmware check|update` (device firmware through fwupd),
`toren-sysd`, materialisation into `/usr/share/toren/` and `/etc/toren/`, and any future
privileged action. There is no shipped `toren-firmware` executable; the command in the tree
is `toren firmware` (`desktop/cmd/toren/src/upkeep.rs`).

- Command injection from a filename, profile field, device label, or package metadata.
- Path traversal — a relative path or symlink resolving outside the directory the helper is
  supposed to write.
- A symlink or hard link planted by a local user so a privileged write lands somewhere else.
- Anything that reads a root-only file and passes it to a subprocess in a way that leaks it.

### The installer

Disk partitioning, ESP creation and formatting, filesystem creation (Btrfs or ext4, with
LUKS2 full-disk encryption when selected), GRUB installation for UEFI or legacy BIOS, and
the user and hostname setup in `installation/toren-installer.sh`. Secure Boot enrolment is
not part of the installer: Secure Boot is unsupported and must be disabled to boot.

- An unescaped or unvalidated value from a device label, a hostname, or a profile reaching a
  shell in the installer.
- Destructive partitioning on a device that was not unambiguously selected.
- A kernel or firmware package installed from removable media, or from a source other than
  the configured signed repositories, without verification.

### Packaging

- A Toren package writing outside `/usr/share/toren/` and `/etc/toren/`, into another package's
  files, or into `~`.
- A setuid or file-capability bit on a binary that does not need one.
- A post-install script running with privileges it does not require, or a dependency pulled
  from a repository not listed in `system/xbps.d/toren.conf`.
- A profile able to introduce a package, a firmware file, or a kernel flavour outside the
  reviewed set.

### The overlay model specifically

The overlay is the design's load-bearing trust boundary: a user file in
`~/.config/toren/user_edits/` wins over the packaged base at its mirrored path. Reports that an
overlay file can be made to win at a privileged path, or that materialisation copies one
outside its mirrored directory, are in scope and taken seriously.

## What is not a security issue

File these as normal issues, using the hardware support form where it applies:

- A laptop that fails to boot, suspend, or accelerate its GPU without matching a profile.
- A crash, a wrong value, a broken layout, a lost setting.
- A build that is unreproducible or a package that is missing — these matter, but report them
  as bugs and they will be triaged.
- A vulnerability in Void Linux's own packages. Those are fixed upstream; report them to Void
  Linux unless the fix is present in Void Linux and missing from Toren after Toren's repository is current.

## Supported versions

| Toren release                                                     | Status            | Security fixes |
| ----------------------------------------------------------------- | ----------------- | -------------- |
| `0.3.1-beta.1` (tag `v0.3.1-beta.1`)                              | Current           | Yes            |
| Earlier betas (`0.3.0-beta.1`, `0.2.x-beta.1`, `0.1.0-beta.x`)    | Superseded        | No             |

`0.3.1-beta.1` is the latest release. Installed machines do not all follow the same
branch: `toren update` follows `main` by default, and follows `dev-unstable` only when the
machine selects it (`toren update --unstable`, `--channel unstable`, or
`toren channel set unstable` — see `desktop/cmd/toren/src/lib.rs` and
`desktop/cmd/toren/src/update.rs`). On either branch, the update takes the newest commit whose
CI passed on the official repository, `https://github.com/mohitjoer/Toren-Linux`, unless
the user explicitly passes `--force` (take the branch tip without checking CI); a fix
therefore reaches a machine as soon as it is merged to the branch that machine follows and
CI has passed on it. When a later
release line starts, the previous one moves to security fixes only.

**Base layer: Void Linux (rolling).** Security updates for the substrate arrive through Void Linux's
own repository and reach users through `tpm update` (or `xbps-install -Su`) or `toren update`. When a fix is present in Void Linux's repository
and absent from an up-to-date Toren installation, that is a Toren bug — report it here.
