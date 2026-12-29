#!/bin/sh
# Tests for installation/apply-repo.sh.
#
# 1. Coverage: every repository path build-iso-void.sh installs from must be
#    installed by apply-repo.sh too, or `toren update` would leave that part of
#    an installed system behind. Paths only the live ISO needs are listed in
#    LIVE_ONLY with the reason.
# 2. A real run into a temporary root puts the key files where the ISO does.
set -eu

REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
APPLY="$REPO_ROOT/installation/apply-repo.sh"
BUILD="$REPO_ROOT/installation/build-iso-void.sh"

sh -n "$APPLY"

# Sources apply-repo.sh does not need to name:
# - mklive's boot splash data and build tooling: the live ISO's.
# - ../toren-store: the ISO may build toren-store from
#   its standalone repository; apply-repo.sh builds it with cargo from
#   Toren's own copy (desktop/cmd/toren-store), which store-sync keeps
#   byte-identical.
LIVE_ONLY="
public/branding/boot-splash.png
installation/binary-checksums.txt
../toren-store
"

fail=0
for src in $(grep -oE '"\$REPO_ROOT/[A-Za-z0-9._/-]+' "$BUILD" | sed 's#^"\$REPO_ROOT/##' | sort -u); do
	case " $(echo $LIVE_ONLY) " in *" $src "*) continue ;; esac
	# Covered when apply-repo.sh names the path, or a directory above it.
	p=$src
	covered=0
	while [ -n "$p" ] && [ "$p" != "." ]; do
		if grep -qF "$p" "$APPLY"; then covered=1; break; fi
		p=$(dirname "$p")
	done
	if [ "$covered" -ne 1 ]; then
		echo "apply-repo_test: build-iso-void.sh installs $src, apply-repo.sh does not" >&2
		fail=1
	fi
done
[ "$fail" -eq 0 ] || exit 1

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
# A file left by an older Toren (removed from the repository since) is
# deleted on update; a symlink the ISO adds stays.
mkdir -p "$T/root/usr/share/toren/shell-desktop/modules/settings"
echo old >"$T/root/usr/share/toren/shell-desktop/settings.qml"
echo old >"$T/root/usr/share/toren/shell-desktop/modules/settings/BarConfig.qml"
mkdir -p "$T/root/usr/share/toren/store/catalog/themes"
echo old >"$T/root/usr/share/toren/store/catalog/themes/toren-void.json"
mkdir -p "$T/root/usr/share/toren/backgrounds"
echo old >"$T/root/usr/share/toren/backgrounds/gone.png"
ln -s toren "$T/root/usr/share/toren/shell-desktop/old-link"
sh "$APPLY" --no-packages --no-build "$REPO_ROOT" "$T/root" >"$T/log" 2>&1 || { cat "$T/log"; exit 1; }
for f in \
	usr/share/toren/shell/hub.qml \
	usr/share/toren/shell/tweaks.qml \
	usr/share/applications/toren-tweaks.desktop \
	usr/share/applications/toren-assistant.desktop \
	usr/share/icons/hicolor/scalable/apps/toren-assistant.svg \
	usr/share/toren/shell-desktop/shell.qml \
	usr/share/toren/shell-desktop/toren/TorenBridge.qml \
	usr/share/toren/shell-desktop/matugen/config.toml \
	usr/share/toren/hyprland/binds.conf \
	usr/share/toren/runit/services/quickshell/run \
	usr/share/toren/session/binds.json \
	usr/share/toren/store/catalog/plugins/media-hud.json \
	usr/share/toren/hardware/models/generic-laptop.yaml \
	usr/share/toren/hardware/system/udev/80-nvidia-pm.rules \
	usr/share/toren/hardware/system/modprobe.d/nvidia-optimus.conf \
	usr/share/glib-2.0/schemas/org.toren.shell.gschema.xml \
	usr/share/toren/backgrounds/forest.png \
	usr/bin/toren-session \
	usr/bin/toren-installer \
	usr/share/polkit-1/actions/dev.torenos.settings.policy \
	etc/nftables.conf; do
	[ -e "$T/root/$f" ] || { echo "apply-repo_test: $f was not installed" >&2; exit 1; }
done
for f in shell-desktop/settings.qml shell-desktop/modules/settings store/catalog/themes/toren-void.json backgrounds/gone.png; do
	[ ! -e "$T/root/usr/share/toren/$f" ] || { echo "apply-repo_test: the removed $f is still installed" >&2; exit 1; }
done
[ -L "$T/root/usr/share/toren/shell-desktop/old-link" ] || { echo "apply-repo_test: an older image's symlink was removed" >&2; exit 1; }
[ -x "$T/root/usr/bin/toren-session" ] || { echo "apply-repo_test: toren-session is not executable" >&2; exit 1; }
grep -qx 'preserve=/usr/lib/os-release' "$T/root/etc/xbps.d/toren.conf" || { echo "apply-repo_test: a base-files update would rename the system to Void" >&2; exit 1; }
# A system service without a log prints on the screen in front, over the boot splash.
for s in ananicy-cpp toren-boot-guard toren-maintenance zramen; do
	[ -x "$T/root/etc/sv/$s/log/run" ] || { echo "apply-repo_test: $s has no log; its output shows on the screen during boot" >&2; exit 1; }
done
# lspci wakes a sleeping NVIDIA card and holds the login for over a second.
if grep -nE '^[^#]*lspci' "$REPO_ROOT"/session/toren-*; then
	echo "apply-repo_test: a login script runs lspci" >&2
	exit 1
fi

# The second graphics card's driver leaves the initramfs only where another card
# drives the screen.
MIG="$REPO_ROOT/migrations/system/1798095802.sh"
gpu() { mkdir -p "$T/pci/$1"; echo 0x030000 >"$T/pci/$1/class"; echo "$2" >"$T/pci/$1/vendor"; echo "$3" >"$T/pci/$1/boot_vga"; }
second_gpu() {
	rm -rf "$T/mig"; mkdir -p "$T/mig/etc/dracut.conf.d"; : >"$T/mig/etc/dracut.conf.d/50-plymouth.conf"
	ROOT="$T/mig" TOREN_PCI="$T/pci" sh "$MIG" >/dev/null
	[ -f "$T/mig/etc/dracut.conf.d/30-toren-second-gpu.conf" ] && [ -f "$T/mig/etc/modprobe.d/toren-second-gpu.conf" ]
}
gpu a 0x8086 1
if second_gpu; then echo "apply-repo_test: nouveau was left out without an NVIDIA card" >&2; exit 1; fi
gpu b 0x10de 0
second_gpu || { echo "apply-repo_test: the second card's driver is still in the initramfs" >&2; exit 1; }
# NVIDIA's own driver too, and only where nouveau was
MIG2="$REPO_ROOT/migrations/system/1798537250.sh"
ROOT="$T/mig" sh "$MIG2" >/dev/null
grep -q ' nouveau nvidia nvidia_drm ' "$T/mig/etc/dracut.conf.d/30-toren-second-gpu.conf" || { echo "apply-repo_test: the official NVIDIA driver is still in the initramfs" >&2; exit 1; }
MIG3="$REPO_ROOT/migrations/system/1798539371.sh"
ROOT="$T/mig" sh "$MIG3" >/dev/null; ROOT="$T/mig" sh "$MIG3" >/dev/null
[ "$(grep -cx 'blacklist nvidia' "$T/mig/etc/modprobe.d/toren-second-gpu.conf")" = 1 ] || { echo "apply-repo_test: the start still waits for the second card" >&2; exit 1; }
MIG4="$REPO_ROOT/migrations/system/1798562796.sh"
ROOT="$T/mig" sh "$MIG4" >/dev/null; ROOT="$T/mig" sh "$MIG4" >/dev/null
[ "$(grep -cx 'blacklist nvidia_drm' "$T/mig/etc/modprobe.d/toren-second-gpu.conf")" = 1 ] || { echo "apply-repo_test: nvidia_drm still brings the second card's driver in early" >&2; exit 1; }
mkdir -p "$T/mig-none"; ROOT="$T/mig-none" sh "$MIG4" >/dev/null
[ ! -e "$T/mig-none/etc" ] || { echo "apply-repo_test: a driver was held back without a second card" >&2; exit 1; }
rm "$T/mig/etc/dracut.conf.d/30-toren-second-gpu.conf"
ROOT="$T/mig" sh "$MIG2" >/dev/null
[ ! -e "$T/mig/etc/dracut.conf.d/30-toren-second-gpu.conf" ] || { echo "apply-repo_test: a driver was left out without a second card" >&2; exit 1; }
gpu a 0x8086 0; gpu b 0x10de 1
if second_gpu; then echo "apply-repo_test: the driver of the card that drives the screen was left out" >&2; exit 1; fi

# toren update builds the tools on the machine, so what they need is installed first.
# A 0.2.5 system has no cargo.
pk=$(grep -n 'xbps-install -Sy' "$APPLY" | head -1 | cut -d: -f1)
bl=$(grep -n 'cargo build --release' "$APPLY" | head -1 | cut -d: -f1)
[ "$pk" -lt "$bl" ] || { echo "apply-repo_test: the tools are built before cargo is installed" >&2; exit 1; }
for p in cargo gcc pkg-config dbus-devel gdk-pixbuf-devel zlib-devel; do
	grep -qx "    - $p" "$REPO_ROOT/system/packages-void.yaml" || { echo "apply-repo_test: $p is not in the package list; the tools do not build on a machine" >&2; exit 1; }
done

# The system's name follows toren's version: 0.3.0-beta.1 is "Toren Linux 0.3.0 Beta".
ver=$(sed -n 's/^version = "\(.*\)"/\1/p' "$REPO_ROOT/desktop/cmd/toren/Cargo.toml" | head -1)
grep -qF "VERSION: &str = \"$ver\"" "$REPO_ROOT/desktop/cmd/toren/src/helpers.rs" || { echo "apply-repo_test: helpers.rs is not version $ver" >&2; exit 1; }
case $ver in *-beta*) name="Toren Linux ${ver%%-*} Beta" ;; *) name="Toren Linux ${ver%%-*}" ;; esac
for f in build-iso-void.sh toren-installer.sh; do
	if grep -E 'PRETTY_NAME=|Toren Linux (Beta|[0-9])' "$REPO_ROOT/installation/$f" | grep -vF "$name"; then
		echo "apply-repo_test: $f does not name the system $name" >&2
		exit 1
	fi
done

# An installed system gets the new name; one with another name keeps it.
MIG="$REPO_ROOT/migrations/system/1798361258.sh"
mkdir -p "$T/name/usr/lib" "$T/name/etc"
printf 'NAME="Toren Linux"\nPRETTY_NAME="Toren Linux Beta 001"\nID=toren\nVERSION_ID="0.1"\nVERSION_CODENAME=beta-001\n' >"$T/name/usr/lib/os-release"
echo '  #   Toren Linux Beta 001 (\m)' >"$T/name/etc/issue"
ROOT="$T/name" sh "$MIG" >/dev/null
ROOT="$T/name" sh "$MIG" >/dev/null
grep -qx 'PRETTY_NAME="Toren Linux 0.3.0 Beta"' "$T/name/usr/lib/os-release" && grep -qx 'VERSION_ID="0.3.0"' "$T/name/usr/lib/os-release" &&
	grep -qxF '  #   Toren Linux 0.3.0 Beta (\m)' "$T/name/etc/issue" || { echo "apply-repo_test: the system kept its old name" >&2; exit 1; }
printf 'PRETTY_NAME="Void Linux"\nID=void\n' >"$T/name/usr/lib/os-release"
ROOT="$T/name" sh "$MIG" >/dev/null
grep -qx 'PRETTY_NAME="Void Linux"' "$T/name/usr/lib/os-release" || { echo "apply-repo_test: a Void system was renamed" >&2; exit 1; }

# An installed system points at the website; an address the user changed stays.
MIG="$REPO_ROOT/migrations/system/1798378000.sh"
printf 'ID=toren\nHOME_URL="https://github.com/mohitjoer/Toren-Linux"\nSUPPORT_URL="https://github.com/mohitjoer/Toren-Linux/issues"\n' >"$T/name/usr/lib/os-release"
echo '  ##%   https://torenos.dev' >"$T/name/etc/motd"
ROOT="$T/name" sh "$MIG" >/dev/null
ROOT="$T/name" sh "$MIG" >/dev/null
grep -qx 'HOME_URL="https://torenlinux.dev"' "$T/name/usr/lib/os-release" && grep -qx 'SUPPORT_URL="https://github.com/mohitjoer/Toren-Linux/issues"' "$T/name/usr/lib/os-release" &&
	grep -qx '  ##%   https://torenlinux.dev' "$T/name/etc/motd" || { echo "apply-repo_test: the system keeps its old address" >&2; exit 1; }
printf 'ID=void\nHOME_URL="https://github.com/mohitjoer/Toren-Linux"\n' >"$T/name/usr/lib/os-release"
ROOT="$T/name" sh "$MIG" >/dev/null
if grep -q torenlinux.dev "$T/name/usr/lib/os-release"; then echo "apply-repo_test: a Void system got Toren's address" >&2; exit 1; fi

# hyprland-guiutils owns hyprland-dialog. Toren's script over it had no buttons; an
# installed system gets the package's file back, and is asked again if that failed.
[ ! -e "$T/root/usr/bin/hyprland-dialog" ] && ! find "$REPO_ROOT/system/helpers" -name hyprland-dialog | grep -q . ||
	{ echo "apply-repo_test: Toren installs its own hyprland-dialog" >&2; exit 1; }
MIG="$REPO_ROOT/migrations/system/1798373175.sh"
mkdir -p "$T/dlg/usr/bin" "$T/dlgbin"
printf '#!/bin/sh\necho "$*" >>"%s/dlg.log"\n[ ! -f "%s/dlg.ok" ] || echo real >"%s/dlg/usr/bin/hyprland-dialog"\n' "$T" "$T" "$T" >"$T/dlgbin/xbps-install"
chmod +x "$T/dlgbin/xbps-install"
printf '#!/bin/sh\n# hyprland-dialog fallback for Toren Linux\n' >"$T/dlg/usr/bin/hyprland-dialog"
if PATH="$T/dlgbin:$PATH" ROOT="$T/dlg" sh "$MIG" >/dev/null 2>&1; then echo "apply-repo_test: the dialog was not restored, but the migration says it was" >&2; exit 1; fi
: >"$T/dlg.ok"
PATH="$T/dlgbin:$PATH" ROOT="$T/dlg" sh "$MIG" >/dev/null
PATH="$T/dlgbin:$PATH" ROOT="$T/dlg" sh "$MIG" >/dev/null
grep -qx real "$T/dlg/usr/bin/hyprland-dialog" && [ "$(grep -c hyprland-guiutils "$T/dlg.log")" = 2 ] ||
	{ echo "apply-repo_test: Hyprland's dialog was not put back once" >&2; exit 1; }
echo "apply-repo_test: ok"
