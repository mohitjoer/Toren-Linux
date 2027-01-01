# System services

Host services Toren configures, and the runit services under
[`system/runit/services/`](../system/runit/services/). Packages are listed in
[`system/packages-void.yaml`](../system/packages-void.yaml).

The live ISO ([`installation/build-iso-void.sh`](../installation/build-iso-void.sh)) and
the installed system ([`installation/toren-installer.sh`](../installation/toren-installer.sh))
each link services into `/etc/runit/runsvdir/default` from their own `for svc in` list.
Both lists include `dbus`, `seatd`, `elogind`, `udevd`, `NetworkManager`, `bluetoothd`,
`acpid`, `turnstiled`, `tlp`, `zramen`, `chronyd`, `nftables`, `cupsd`, `toren-sysd`,
`toren-boot-guard`, `socklog-unix`, `nanoklogd`, `earlyoom` and `toren-maintenance`.
The installer also names `ananicy-cpp` and `thermald` in that loop. The ISO links
`scx-lavd` when `/usr/bin/scx_lavd` and `/etc/sv/scx-lavd` exist, links `ananicy-cpp`
when `/usr/bin/ananicy-cpp` and `/etc/sv/ananicy-cpp` exist, and links `thermald`
when `/etc/sv/thermald` exists.
[`installation/build-iso-void_test.sh`](../installation/build-iso-void_test.sh) fails
if `chronyd`, `nftables`, `cupsd` or `tlp` drops out of either `for svc in` list.

| Need                     | Package                | Runit service               | Notes                                                                                                                                                                                                                  |
| ------------------------ | ---------------------- | --------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Clock sync               | `chrony`               | `chronyd`                   | Without it the clock drifts until TLS, `toren update` and package signature checks fail                                                                                                                                |
| Inbound firewall         | `nftables`             | `nftables`                  | Loads `/etc/nftables.conf`, Toren's ruleset below                                                                                                                                                                      |
| Removable media          | `udisks2`              | none (D-Bus activated)      | Lets Toren Files and gvfs mount USB drives and SD cards without root                                                                                                                                                        |
| Firmware updates         | `fwupd`                | none (D-Bus activated)      | `fwupdmgr refresh && fwupdmgr update` updates BIOS, SSD and dock firmware from LVFS                                                                                                                                    |
| Printing                 | `cups`, `cups-filters` | `cupsd`                     | Add printers in Settings > Printers, or `toren printer`                                                                                                                                                                                 |
| Device power saving      | `tlp`                  | `tlp`                       | USB autosuspend, Wi-Fi power save, SATA and PCIe runtime PM. CPU governor, EPP and platform profile stay with `toren-sysd`; [`system/tlp.d/01-toren-cpu.conf`](../system/tlp.d/01-toren-cpu.conf) disables them in tlp |
| Privileged control       | (none)                 | `toren-sysd`                | `/usr/bin/toren-sysd`, socket `/run/toren/sysd.sock`. Owns the CPU governor, EPP and platform profile                                                                                                                   |
| System log               | `socklog-void`         | `socklog-unix`, `nanoklogd` | Kernel and daemon messages under `/var/log/socklog`                                                                                                                                                                    |
| Scheduled maintenance    | (none)                 | `toren-maintenance`         | Weekly fstrim, monthly btrfs scrub, daily disk health (SMART), the snapshot list in the boot menu, one-shot mirror pick and host-only initramfs, charge-limit re-apply, and post-reinstall cleanup, no cron daemon |
| Out-of-memory protection | `earlyoom`             | `earlyoom`                  | Avoids Hyprland, quickshell and `toren`; prefers chrome, firefox, electron and java                                                                                                                                   |
| Boot health              | (none)                 | `toren-boot-guard`          | After three boots where seatd or toren-sysd stay down, starts the newest snapshot of the boot menu once, then older ones if it fails too; its notes are in `/var/lib/toren/boot-rescue`. Also loads a second NVIDIA card when `/etc/modprobe.d/toren-second-gpu.conf` exists |
| Scheduler                | (not in the package list) | `scx-lavd`               | Linked only when `/usr/bin/scx_lavd` and `/etc/sv/scx-lavd` exist. Runs `scx_lavd --autopower`                                                                                                                                     |
| Process priority         | (not in the package list) | `ananicy-cpp`            | Auto-nice from [`system/ananicy/`](../system/ananicy/). The ISO links it when the binary exists; the installer names it in the enable loop                                                                            |
| Thermal management       | `thermald`             | `thermald`                  | Stays up only with Intel coretemp sensors, and stays down in a virtual machine. See below                                                                                                                             |

## Firewall

The ruleset lives in [`system/nftables/nftables.conf`](../system/nftables/nftables.conf) and is
installed as `/etc/nftables.conf`.

- **Inbound:** dropped unless it belongs to a connection the machine started. Loopback,
  ICMP/ICMPv6 (needed for IPv6 and path MTU discovery), DHCPv6 replies, and DHCP/DNS requests
  for NetworkManager's hotspot (`10.42.0.0/16`) are accepted.
- **Outbound:** everything is allowed.
- **Forwarding:** not touched. Docker and Podman manage their own NAT and forwarding rules.

The file replaces only its own table (`inet toren_filter`) and never runs `flush ruleset`.
To apply a change, reload the file with `sudo nft -f /etc/nftables.conf`; that leaves
Docker's and Podman's rules alone. **Don't** use `sv restart nftables` for this: the Void
service's `finish` script runs `nft flush ruleset` when it stops, which also removes the
container tools' rules until they restart.

To accept something from the network, use Settings > Firewall or `sudo toren firewall allow`
(`toren firewall` lists the known services; any port can be given too). The choices are kept in
`/etc/toren/firewall.json` and written as rules to `/etc/toren/firewall.d/allowed.nft`, which the
ruleset includes, so an update that replaces `/etc/nftables.conf` keeps them. Rules of your own can
go in another `.nft` file in that directory. Unless a service needs otherwise, only private
addresses (the local network) are accepted.

`openssh` is installed but `sshd` is not enabled, and the firewall doesn't accept port 22:
`sudo toren enable ssh` and `sudo toren firewall allow ssh`.

`avahi`, `nss-mdns` and `ipp-usb` are installed but off. `sudo toren printer discovery on` (the
switch in Settings > Printers) links `avahi-daemon` and `ipp-usb` and allows mDNS (UDP 5353) from the
local network; `off` undoes all three.

The nftables package installs its own `/etc/nftables.conf`. The ISO build copies Toren's
ruleset over that file after packages land in the rootfs
([`installation/build-iso-void.sh`](../installation/build-iso-void.sh)).

## Secure Boot

**Not supported yet.** The ISO and installed systems boot through an unsigned GRUB, and no
shim or Machine Owner Key enrolment is set up. On a machine with Secure Boot enabled, the
firmware refuses to boot the ISO.

Until it is implemented, disable Secure Boot in the firmware settings before booting the ISO.
Implementing it means either shipping a signed shim with MOK enrolment in the installer, or
signing GRUB and the kernel with machine-local keys (`sbctl`); the decision is open in
[`roadmap.md`](roadmap.md).

## System log (socklog)

`socklog-void` provides `socklog-unix` (daemon messages) and `nanoklogd` (kernel
messages), logging to `/var/log/socklog/`. With no `-u`, Toren's `journalctl` helper
([`system/helpers/journalctl`](../system/helpers/journalctl)) reads those files.
`toren doctor` reports whether the `socklog-unix` and `nanoklogd` services are running.

## Scheduled maintenance

`toren-maintenance` is a runit service with a sleep loop (no cron daemon): it runs
`fstrim -av` weekly and `btrfs scrub start -B /` monthly on a btrfs root, skipping
hardware or filesystems that do not support it, and waits until uptime reaches 600 seconds
before those checks. The loop sleeps a day between checks and runs `toren disk-health`
daily. On boot it also re-applies the battery charge limit (`toren-charge-limit-apply`),
runs `toren mirror fastest` once (unless `/etc/xbps.d/00-toren-mirror.conf` already exists),
rebuilds a host-only initramfs when `/var/lib/toren/maintenance/hostonly-initramfs-pending`
is set, updates `/boot/grub/grub.cfg` when `/.snapshots` changes, and handles post-reinstall
app restoration (`toren-restore-apps`) and 30-day `@before-reinstall-*` removal
([`system/runit/services/toren-maintenance/run`](../system/runit/services/toren-maintenance/run)).

## Out-of-memory protection

`earlyoom` runs as
`earlyoom -r 3600 -m 10 -s 10 --avoid 'Hyprland|quickshell|toren' --prefer 'chrome|firefox|electron|java'`
([`system/runit/services/earlyoom/run`](../system/runit/services/earlyoom/run)).

## Thermal management

`thermald` is linked on the installed system whenever `/etc/sv/thermald` exists, and
on the ISO the same way. Whether the process stays up is decided at boot by
[`system/runit/sv-conf/thermald/conf`](../system/runit/sv-conf/thermald/conf): the CPU
must be GenuineIntel, the machine must not be a hypervisor guest, and a
`/sys/devices/platform/coretemp.*` sensor must exist. Otherwise the service runs
`sv down` and stays down. The migration
[`migrations/system/1795586900.sh`](../migrations/system/1795586900.sh) creates the
symlink when `/proc/cpuinfo` matches Intel; that check is weaker than the boot conf.
