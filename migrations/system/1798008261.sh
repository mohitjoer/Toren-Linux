#!/bin/sh
echo "Show the Toren logo instead of console text while starting and shutting down"

# Two leftovers of older installers:
#
# - GRUB prints "Loading Linux ..." and "Loading initial ramdisk ...", which stay
#   on screen until the splash starts.
# - Plymouth's DRM renderer was deleted. The one that was left cannot draw while
#   the desktop still holds the display, so a shutdown began with console text.
#   Put the package's file back and rebuild the initramfs, which carries it and
#   the logo.
set -eu

ROOT="${ROOT:-}"

[ ! -f "$ROOT/etc/toren-live" ] || exit 0
# Not os-release: a base-files update puts Void's back, and this would be recorded
# as done on a machine that still needs it. Toren's splash is what matters here.
grep -qx 'Theme=toren' "$ROOT/etc/plymouth/plymouthd.conf" 2>/dev/null || exit 0

LINUX="$ROOT/etc/grub.d/10_linux"
LOADING="^[[:space:]]*echo[[:space:]]*'\$(echo \"\$message\" | grub_quote)'\$"
if [ -f "$LINUX" ] && grep -q "$LOADING" "$LINUX"; then
	sed -i "/$LOADING/d" "$LINUX"
	if [ -z "$ROOT" ] && [ -f /boot/grub/grub.cfg ]; then
		grub-mkconfig -o /boot/grub/grub.cfg >/dev/null 2>&1 ||
			echo "  grub-mkconfig failed; run: sudo update-grub"
	fi
fi

[ -d "$ROOT/usr/share/plymouth/themes/toren" ] || exit 0
DRM="$ROOT/usr/lib/plymouth/renderers/drm.so"
[ ! -f "$DRM" ] || exit 0

xbps-install -r "${ROOT:-/}" -Sfy plymouth >/dev/null
if [ ! -f "$DRM" ]; then
	echo "  the plymouth package did not restore $DRM" >&2
	exit 1
fi

# An image build makes its own initramfs.
[ -z "$ROOT" ] || exit 0

# Every installed kernel, so an older one picked in GRUB shows the logo too. If
# one fails, remove the renderer again so that the next update retries.
for img in /boot/initramfs-*.img; do
	[ -f "$img" ] || continue
	kver=${img#/boot/initramfs-}
	kver=${kver%.img}
	[ -d "/usr/lib/modules/$kver" ] || continue
	echo "  rebuilding the initramfs for $kver"
	if dracut --force --quiet "$img.toren-new" "$kver" && [ -s "$img.toren-new" ]; then
		mv -f "$img.toren-new" "$img"
	else
		rm -f "$img.toren-new" "$DRM"
		echo "  dracut failed for $kver" >&2
		exit 1
	fi
done
