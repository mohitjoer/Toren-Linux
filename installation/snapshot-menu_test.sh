#!/bin/sh
# Tests for session/grub/40_toren_snapshots: which snapshots the boot menu
# offers, and with which kernel.
set -eu
REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail() { echo "snapshot-menu_test: $*" >&2; exit 1; }

boot="$T/boot"
snaps="$T/snapshots"
mkdir -p "$boot" "$snaps"
kernel() { mkdir -p "$1"; : >"$1/vmlinuz-$2"; : >"$1/initramfs-$2.img"; }
modules() { mkdir -p "$snaps/$1/usr/lib/modules/$2"; }

kernel "$boot" 6.12.9_1
kernel "$boot" 6.18.70_1
# Holds its own /boot, as on an install that is not encrypted.
modules pre-update-1 6.6.1_1
kernel "$snaps/pre-update-1/boot" 6.6.1_1
# /boot is elsewhere: the newest kernel this snapshot has modules for.
modules pre-update-2 6.12.9_1
# No kernel fits.
modules manual-3 5.1.1_1

export GRUB_DEVICE_UUID=1234-abcd GRUB_CMDLINE_LINUX=rd.luks.uuid=x TOREN_SNAPSHOT_DIR="$snaps" TOREN_BOOT_DIR="$boot" grub_probe=false
out=$(sh "$REPO_ROOT/session/grub/40_toren_snapshots" 2>/dev/null)
has() { printf '%s\n' "$out" | grep -qF -- "$1" || fail "the menu has no: $1"; }
has 'submenu "Toren Linux snapshots"'
has 'menuentry "Toren Linux (snapshot pre-update-1)"'
has 'linux /@snapshots/pre-update-1/boot/vmlinuz-6.6.1_1 root=UUID=1234-abcd ro rootflags=subvol=@snapshots/pre-update-1 rd.overlay=1 rd.luks.uuid=x'
has 'initrd /@snapshots/pre-update-1/boot/initramfs-6.6.1_1.img'
has 'vmlinuz-6.12.9_1 root=UUID=1234-abcd ro rootflags=subvol=@snapshots/pre-update-2 rd.overlay=1'
! printf '%s\n' "$out" | grep -q manual-3 || fail "a snapshot no kernel fits is in the menu"
if command -v grub-script-check >/dev/null 2>&1; then
	printf '%s\n' "$out" >"$T/menu.cfg"
	grub-script-check "$T/menu.cfg" || fail "GRUB cannot read the menu"
fi

rm -rf "$snaps"/*
[ -z "$(sh "$REPO_ROOT/session/grub/40_toren_snapshots" 2>/dev/null)" ] || fail "an empty submenu"
echo "snapshot-menu_test: ok"
