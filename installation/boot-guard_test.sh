#!/bin/sh
# Tests for toren-boot-guard: which snapshot is started when the system does not
# come up, and that the computer never restarts for ever. Nothing real is touched:
# the system is a directory, and sv, mount, grub-reboot and reboot are stand-ins.
set -eu
REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail() { echo "boot-guard_test: $*" >&2; cat "$T/log" >&2; exit 1; }

mkdir -p "$T/bin"
tool() { printf '#!/bin/sh\n%s\n' "$2" >"$T/bin/$1"; chmod +x "$T/bin/$1"; }
tool sv '[ ! -e "$T/broken" ] && echo "run: $2: (pid 1) 1s"'
tool sleep 'exit 0'
tool pause 'exit 0'
tool sync 'exit 0'
tool modinfo '[ ! -e "$T/no-nvidia" ]'
tool modprobe 'echo "$1" >>"$T/loaded"'
tool reboot 'echo reboot >>"$T/did"'
tool grub-reboot '[ ! -e "$T/no-grub" ] || exit 1; echo "next_entry=$1" >"$T/disk/@/boot/grub/grubenv"'
tool grub-editenv '[ "$2 $3" = "unset next_entry" ] && : >"$1"'
tool findmnt 'echo "/dev/vda2[/@snapshots]"'
# the disk, "mounted": what is in it stays there
tool mount 'for a; do last=$a; done; rmdir "$last"; ln -s "$T/disk" "$last"'
tool umount 'rm "$1"; mkdir "$1"'
export T PATH="$T/bin:$PATH"

new() {
	rm -rf "$T/disk" "$T/snap" "$T/did" "$T/broken" "$T/no-grub"
	mkdir -p "$T/disk/@/boot/grub" "$T/disk/@/var/lib/toren" "$T/disk/@/.snapshots" "$T/disk/@/proc"
	echo 'root=UUID=1 ro rootflags=subvol=@ quiet' >"$T/disk/@/proc/cmdline"
	echo 'submenu "Toren Linux snapshots" --class toren {' >"$T/disk/@/boot/grub/grub.cfg"
	: >"$T/disk/@/boot/grub/grubenv"
}
snap() { mkdir -p "$T/disk/@/.snapshots/$1"; [ "${2:-}" = unlisted ] || echo "    menuentry \"Toren Linux (snapshot $1)\" --class toren {" >>"$T/disk/@/boot/grub/grub.cfg"; }
start() { rm -f "$T/did"; TOREN_GUARD_ROOT=$1 sh "$REPO_ROOT/system/runit/services/toren-boot-guard/run" >"$T/log" 2>&1; }
system() { start "$T/disk/@"; }
snapshot() { # NAME: as GRUB does, from a copy that is gone afterwards
	rm -rf "$T/snap"
	mkdir -p "$T/snap/proc" "$T/snap/.snapshots" "$T/snap/run/toren"
	echo "root=UUID=1 ro rootflags=subvol=@snapshots/$1 rd.overlay=1 quiet" >"$T/snap/proc/cmdline"
	start "$T/snap"
}
next() { sed -n 's/^next_entry=Toren Linux snapshots>Toren Linux (snapshot \(.*\))$/\1/p' "$T/disk/@/boot/grub/grubenv"; }
rebooted() { [ -e "$T/did" ]; }
three() { system; ! rebooted || fail "it gave up after one failure"; system; ! rebooted || fail "it gave up after two"; system; }

# The newest by date, not by name
new
snap pre-update-20251101-080000; snap pre-install-20251201-080000; snap manual-20251224-080000
system
! rebooted && grep -q 'status=success' "$T/disk/@/var/lib/toren/boot-status" || fail "a healthy system was touched"
: >"$T/broken"
three
rebooted && [ "$(next)" = manual-20251224-080000 ] || fail "not the newest snapshot: $(next)"

# It works: said so, and the system is tried again at the next start
rm "$T/broken"
snapshot manual-20251224-080000
! rebooted || fail "a working rescue was restarted"
[ "$(cat "$T/snap/run/toren/rescue")" = manual-20251224-080000 ] || fail "nobody is told about the rescue"
[ -z "$(next)" ] || fail "the snapshot would be started for ever"
: >"$T/broken"
snap manual-20251225-080000
system
rebooted && [ "$(next)" = manual-20251224-080000 ] || fail "not the snapshot that worked: $(next)"
rm "$T/broken"
system
[ ! -e "$T/disk/@/var/lib/toren/boot-rescue" ] && ! rebooted || fail "a system that is back still has its rescue notes"

# Nothing comes up: each snapshot once, the newest first, and then it stays on
new
snap pre-update-20251101-080000; snap pre-install-20251201-080000; snap manual-20251224-080000
: >"$T/broken"
three
for want in manual-20251224-080000 pre-install-20251201-080000 pre-update-20251101-080000; do
	rebooted && [ "$(next)" = "$want" ] || fail "expected $want, not $(next)"
	snapshot "$want"
	rebooted && [ -z "$(next)" ] || fail "$want failed and nothing older is tried"
	system
done
! rebooted || fail "it restarts for ever"

# One that worked before and does not any more is not the only one tried
printf 'tried manual-20251224-080000\nworks manual-20251224-080000\n' >"$T/disk/@/var/lib/toren/boot-rescue"
system
[ "$(next)" = manual-20251224-080000 ] || fail "not the one that worked"
snapshot manual-20251224-080000
system
[ "$(next)" = pre-install-20251201-080000 ] || fail "stuck on one that worked once: $(next)"

# A snapshot the boot menu does not have cannot be started
new
snap pre-update-20251101-080000; snap manual-20251224-080000 unlisted
: >"$T/broken"
three
[ "$(next)" = pre-update-20251101-080000 ] || fail "a snapshot that is not in the menu was chosen"
new
snap manual-20251224-080000 unlisted
: >"$T/broken"
three
! rebooted || fail "restarted without a snapshot to start"
new
snap manual-20251224-080000
: >"$T/broken"; : >"$T/no-grub"
three
! rebooted || fail "restarted although the boot menu could not be set"

# Chosen by hand in the menu: no rescue, whatever its health
new
snap manual-20251224-080000
snapshot manual-20251224-080000
! rebooted && [ ! -e "$T/snap/run/toren/rescue" ] || fail "a chosen snapshot was taken for a rescue"
: >"$T/broken"
snapshot manual-20251224-080000
! rebooted || fail "a chosen snapshot was restarted"
# A second NVIDIA card's driver is loaded beside the login screen, and only there
new
rm -f "$T/loaded"
system
[ ! -e "$T/loaded" ] || fail "a driver was loaded without a second card"
mkdir -p "$T/disk/@/etc/modprobe.d"; : >"$T/disk/@/etc/modprobe.d/toren-second-gpu.conf"
system; /bin/sleep 0.3
[ "$(tr '\n' ' ' <"$T/loaded")" = "nvidia_drm nvidia_uvm " ] || fail "NVIDIA's driver was not loaded: $(cat "$T/loaded")"
rm "$T/loaded"; : >"$T/no-nvidia"
system; /bin/sleep 0.3
[ "$(cat "$T/loaded")" = nouveau ] || fail "nouveau was not loaded: $(cat "$T/loaded")"
echo "boot-guard_test: ok"
