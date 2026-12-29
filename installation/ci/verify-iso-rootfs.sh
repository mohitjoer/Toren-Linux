#!/bin/sh
# Check that the live rootfs inside a built ISO has its key binaries and that
# their shared libraries resolve. Used by the `iso` job in ci.yml and by
# release.yml (through .github/actions/build-iso).
#
# Usage: installation/ci/verify-iso-rootfs.sh ISO
# Needs root (sudo) for loop mounts.
set -eu

iso=${1:?usage: verify-iso-rootfs.sh ISO}
WORK=$(mktemp -d)
MNT="$WORK/iso"
SQUASH_MNT="$WORK/squash"
ROOTFS_MNT="$WORK/rootfs"
mkdir -p "$MNT" "$SQUASH_MNT" "$ROOTFS_MNT"

cleanup() {
	for m in "$ROOTFS_MNT" "$SQUASH_MNT" "$MNT"; do
		if mountpoint -q "$m"; then sudo umount "$m" || true; fi
	done
	rm -rf "$WORK"
}
trap cleanup EXIT

sudo mount -o loop,ro "$iso" "$MNT"
sudo mount -o loop,ro "$MNT/LiveOS/squashfs.img" "$SQUASH_MNT"

echo "== Checking the image against its checksum =="
(cd "$MNT/LiveOS" && b2sum -c squashfs.img.b2)

TARGET_ROOT="$SQUASH_MNT"
if [ -f "$SQUASH_MNT/LiveOS/rootfs.img" ]; then
	sudo mount -o loop,ro "$SQUASH_MNT/LiveOS/rootfs.img" "$ROOTFS_MNT"
	TARGET_ROOT="$ROOTFS_MNT"
fi

echo "== Checking Hyprland, Quickshell, and Toren binaries in rootfs ($TARGET_ROOT) =="
failed=0
check_binary() {
	bin="$1"
	echo "Checking $bin..."
	if [ ! -f "$TARGET_ROOT$bin" ]; then
		echo "::error::Binary $bin is missing from Live rootfs!"
		failed=$((failed + 1))
		return
	fi
	ldso="$(find "$TARGET_ROOT/usr/lib"* "$TARGET_ROOT/lib"* -name 'ld-linux*.so*' 2>/dev/null | head -n 1 || true)"
	if [ -n "$ldso" ] && [ -x "$ldso" ]; then
		missing=$(LD_LIBRARY_PATH="$TARGET_ROOT/usr/lib:$TARGET_ROOT/lib" "$ldso" --list "$TARGET_ROOT$bin" 2>&1 | grep "not found" || true)
	else
		missing=$(LD_LIBRARY_PATH="$TARGET_ROOT/usr/lib:$TARGET_ROOT/lib" ldd "$TARGET_ROOT$bin" 2>&1 | grep "not found" || true)
	fi
	if [ -n "$missing" ]; then
		echo "::error::Binary $bin has missing shared libraries:"
		echo "$missing"
		failed=$((failed + 1))
	else
		echo "  OK: all shared libraries resolved for $bin"
	fi
}

check_binary "/usr/bin/Hyprland"
check_binary "/usr/bin/toren"
check_binary "/usr/bin/toren-shell"
check_binary "/usr/bin/toren-sysd"
if [ -f "$TARGET_ROOT/usr/bin/quickshell" ]; then
	check_binary "/usr/bin/quickshell"
fi

# The graphical login stack ships in the image and the installer enables it.
# Check every piece here so an ISO with a partial greeter cannot be published.
for f in \
	/usr/share/toren/greeter/shell.qml \
	/usr/share/toren/greeter/Main.qml \
	/usr/share/toren/session/greetd/config.toml \
	/usr/share/toren/session/greetd/sudoers \
	/usr/share/toren/session/toren-greeter \
	/usr/share/toren/session/toren-session; do
	if [ ! -f "$TARGET_ROOT$f" ]; then
		echo "::error::Login stack file $f is missing from the live rootfs!"
		failed=$((failed + 1))
	fi
done
for f in /usr/bin/greetd /usr/bin/weston /usr/share/toren/session/toren-greeter /usr/share/toren/session/toren-session; do
	if [ ! -x "$TARGET_ROOT$f" ]; then
		echo "::error::Login stack executable $f is missing or not executable!"
		failed=$((failed + 1))
	fi
done
if ! grep -q '/usr/bin/pkill -9 -x plymouthd' "$TARGET_ROOT/usr/share/toren/session/greetd/sudoers" 2>/dev/null; then
	echo "::error::Greeter sudoers drop-in cannot kill a stuck plymouthd!"
	failed=$((failed + 1))
fi

# Without the DRM renderer the splash cannot take the screen from a compositor
if [ ! -f "$TARGET_ROOT/usr/lib/plymouth/renderers/drm.so" ]; then
	echo "::error::Plymouth renderers/drm.so is missing: shutdown would show console text!"
	failed=$((failed + 1))
fi
if [ ! -f "$TARGET_ROOT/etc/runit/shutdown.d/00-plymouth.sh" ]; then
	echo "::error::The shutdown splash hook is not installed!"
	failed=$((failed + 1))
fi

# The default file manager: the only one in the image
if [ ! -x "$TARGET_ROOT/usr/bin/toren-yazi" ] || [ ! -f "$TARGET_ROOT/usr/share/applications/toren-yazi.desktop" ]; then
	echo "::error::Toren Files (toren-yazi) is missing: the image has no file manager!"
	failed=$((failed + 1))
fi

# The default app for pictures, documents, video and sound
if [ ! -x "$TARGET_ROOT/usr/bin/toren-viewer" ] || [ ! -f "$TARGET_ROOT/usr/share/applications/org.toren.viewer.desktop" ]; then
	echo "::error::Toren Viewer (toren-viewer) is missing: pictures and documents have no app!"
	failed=$((failed + 1))
fi

# The phone service behind Settings > Phone
if [ ! -x "$TARGET_ROOT/usr/bin/toren-connect" ]; then
	echo "::error::Toren Connect (toren-connect) is missing: phones cannot connect!"
	failed=$((failed + 1))
fi
if [ ! -s "$TARGET_ROOT/usr/share/toren-connect/toren-connect.apk" ]; then
	echo "::error::The Android app that toren-connect hands out is missing!"
	failed=$((failed + 1))
fi

# The chat panel on Super+Z
if [ ! -x "$TARGET_ROOT/usr/bin/toren-assistant" ] || [ ! -f "$TARGET_ROOT/usr/share/applications/toren-assistant.desktop" ]; then
	echo "::error::Toren Assistant (toren-assistant) is missing: Super+Z does nothing!"
	failed=$((failed + 1))
fi

# The package manager
if [ ! -x "$TARGET_ROOT/usr/bin/tpm" ]; then
	echo "::error::tpm, the package manager, is missing!"
	failed=$((failed + 1))
fi

# Plymouth label plugin
if [ ! -f "$TARGET_ROOT/usr/lib/plymouth/label.so" ]; then
	echo "::error::Plymouth label.so is missing from /usr/lib/plymouth!"
	failed=$((failed + 1))
else
	echo "  OK: /usr/lib/plymouth/label.so present"
fi

# No foreign libsystemd requirement in libseat
if [ -f "$TARGET_ROOT/usr/lib/libseat.so.1" ]; then
	if readelf -d "$TARGET_ROOT/usr/lib/libseat.so.1" 2>/dev/null | grep -q "libsystemd.so.0"; then
		echo "::error::/usr/lib/libseat.so.1 is dynamically linked against libsystemd.so.0!"
		failed=$((failed + 1))
	else
		echo "  OK: /usr/lib/libseat.so.1 is native (no libsystemd requirement)"
	fi
fi

if [ "$failed" -gt 0 ]; then
	echo "Rootfs library validation failed with $failed error(s)!"
	exit 1
fi
echo "Rootfs library and binary validation passed cleanly!"
