#!/bin/sh
# Tests for toren-graphics-env: when programs are kept off a second NVIDIA card.
# The cards are files; nothing of this machine is read.
set -eu
REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail() { echo "graphics_env_test: $*" >&2; exit 1; }

mkdir -p "$T/egl" "$T/home/.config/toren/hyprland"
: >"$T/egl/50_mesa.json"
: >"$T/egl/10_nvidia.json"
gpu() { # SLOT VENDOR BOOT_VGA CARD
	d="$T/sys/bus/pci/devices/$1"
	mkdir -p "$d" "$T/sys/class/drm/$4"
	echo 0x030000 >"$d/class"; echo "$2" >"$d/vendor"; echo "$3" >"$d/boot_vga"
	ln -sfn "$d" "$T/sys/class/drm/$4/device"
}
conf() { printf '%s\n' "$1" >"$T/home/.config/toren/hyprland/gpu.conf"; }
# What a program started by the session gets, for each shell the services may use
value() {
	env -i PATH="$PATH" HOME="$T/home" LIBGL_ALWAYS_SOFTWARE=0 TOREN_SYSFS="$T/sys" TOREN_EGL_DIR="$T/egl" "$@" \
		sh -euc '. "$0"; echo "${__EGL_VENDOR_LIBRARY_FILENAMES:-all}"' "$REPO_ROOT/session/toren-graphics-env"
}
mesa="$T/egl/50_mesa.json"

gpu 0000:00:02.0 0x8086 1 card0
gpu 0000:01:00.0 0x10de 0 card1
[ "$(value)" = "$mesa" ] || fail "the second card is started: $(value)"
[ "$(value AQ_DRM_DEVICES=/dev/dri/card0)" = "$mesa" ] || fail "the session's choice of the first card was not understood"
[ "$(value AQ_DRM_DEVICES=/dev/dri/card0:/dev/dri/card1)" = all ] || fail "a session that uses both cards lost one"
[ "$(value __EGL_VENDOR_LIBRARY_FILENAMES=/mine.json)" = /mine.json ] || fail "the person's own value was replaced"
conf 'env = AQ_DRM_DEVICES,/dev/dri/toren-gpu-0000-01-00-0'
[ "$(value)" = all ] || fail "NVIDIA was chosen in Settings and is not used"
conf 'env = AQ_DRM_DEVICES,/dev/dri/toren-gpu-0000-00-02-0'
[ "$(value)" = "$mesa" ] || fail "the first card was chosen in Settings and the second is started"
rm "$T/home/.config/toren/hyprland/gpu.conf"

# NVIDIA drives the screen, or is the only card, or its driver is not there
gpu 0000:00:02.0 0x8086 0 card0; gpu 0000:01:00.0 0x10de 1 card1
[ "$(value)" = all ] || fail "NVIDIA drives the screen and its driver is hidden"
rm -r "$T/sys/bus/pci/devices/0000:00:02.0"
[ "$(value)" = all ] || fail "the only card's driver is hidden"
gpu 0000:00:02.0 0x8086 1 card0; gpu 0000:01:00.0 0x10de 0 card1
rm "$T/egl/10_nvidia.json"
[ "$(value)" = all ] || fail "changed something without the NVIDIA driver"

# prime-run is the way to the card
[ "$(__EGL_VENDOR_LIBRARY_FILENAMES=x sh "$REPO_ROOT/system/helpers/prime-run" sh -c 'echo "${__EGL_VENDOR_LIBRARY_FILENAMES:-all}"')" = all ] || fail "prime-run cannot reach the NVIDIA card"
echo "graphics_env_test: ok"
