#!/bin/sh
echo "Start faster: leave a second NVIDIA card's driver out of the early boot image"

# nouveau's firmware is about three quarters of the initramfs on a laptop with two
# graphics chips, and the boot splash waits until that card has started. The other
# chip drives the screen, so toren-boot-guard loads nouveau beside the login screen.
set -eu

ROOT="${ROOT:-}"
PCI="${TOREN_PCI:-/sys/bus/pci/devices}"

[ ! -f "$ROOT/etc/toren-live" ] || exit 0
# Only an initramfs Toren set up
[ -f "$ROOT/etc/dracut.conf.d/50-plymouth.conf" ] || exit 0

screen=0
second=0
for d in "$PCI"/*; do
	case "$(cat "$d/class" 2>/dev/null)" in 0x03*) ;; *) continue ;; esac
	case "$(cat "$d/vendor" 2>/dev/null)-$(cat "$d/boot_vga" 2>/dev/null)" in
		0x10de-1) exit 0 ;;
		0x10de-*) second=1 ;;
		0x8086-1 | 0x1002-1) screen=1 ;;
	esac
done
[ "$screen" -eq 1 ] && [ "$second" -eq 1 ] || exit 0

mkdir -p "$ROOT/etc/modprobe.d"
printf '# toren-boot-guard loads it, so that the boot does not wait for the card\nblacklist nouveau\n' >"$ROOT/etc/modprobe.d/toren-second-gpu.conf"

CONF="$ROOT/etc/dracut.conf.d/30-toren-second-gpu.conf"
[ ! -f "$CONF" ] || exit 0
printf 'omit_drivers+=" nouveau "\n' >"$CONF"

# An image build makes its own initramfs.
[ -z "$ROOT" ] || exit 0

# Each image is built beside the old one and replaces it only when it is complete. If
# one fails, the setting is removed so that the next update retries.
for img in /boot/initramfs-*.img; do
	[ -f "$img" ] || continue
	kver=${img#/boot/initramfs-}
	kver=${kver%.img}
	[ -d "/usr/lib/modules/$kver" ] || continue
	echo "  rebuilding the initramfs for $kver"
	if dracut --force --quiet "$img.toren-new" "$kver" && [ -s "$img.toren-new" ]; then
		mv -f "$img.toren-new" "$img"
	else
		rm -f "$img.toren-new" "$CONF"
		echo "  dracut failed for $kver; the old image stays" >&2
		exit 1
	fi
done
