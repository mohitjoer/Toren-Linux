#!/bin/sh
echo "Start faster: leave NVIDIA's own driver out of the early boot image too"

# 1798095802 left nouveau out where another card drives the screen. The official
# driver, installed later, came back in: 122 MB instead of 43 MB on an ASUS TUF F15,
# which the boot menu has to read at every start. The system loads it a little later.
set -eu

ROOT="${ROOT:-}"

[ ! -f "$ROOT/etc/toren-live" ] || exit 0
CONF="$ROOT/etc/dracut.conf.d/30-toren-second-gpu.conf"
# Only where a second card was found
[ -f "$CONF" ] || exit 0
! grep -q nvidia "$CONF" || exit 0
OLD=$(cat "$CONF")
printf 'omit_drivers+=" nouveau nvidia nvidia_drm nvidia_modeset nvidia_uvm "\n' >"$CONF"

# An image build makes its own initramfs.
[ -z "$ROOT" ] || exit 0
# Without the driver there is nothing to take out of the image.
[ -d /usr/lib/firmware/nvidia ] && command -v nvidia-smi >/dev/null 2>&1 || exit 0

# Each image is built beside the old one and replaces it only when it is complete. If
# one fails, the setting is put back so that the next update retries.
for img in /boot/initramfs-*.img; do
	[ -f "$img" ] || continue
	kver=${img#/boot/initramfs-}
	kver=${kver%.img}
	[ -d "/usr/lib/modules/$kver" ] || continue
	echo "  rebuilding the initramfs for $kver"
	if dracut --force --quiet "$img.toren-new" "$kver" && [ -s "$img.toren-new" ]; then
		mv -f "$img.toren-new" "$img"
	else
		rm -f "$img.toren-new"
		printf '%s\n' "$OLD" >"$CONF"
		echo "  dracut failed for $kver; the old image stays" >&2
		exit 1
	fi
done
