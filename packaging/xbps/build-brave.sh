#!/bin/sh
# Package Brave, Toren's default browser. Void does not carry it, so the
# official build is turned into an ordinary xbps package: `brave-browser`.
#
# Usage: packaging/xbps/build-brave.sh OUT_DIR   build it, and an index, there
#        packaging/xbps/build-brave.sh --update  update it, only if installed
#
# The newest version and its checksum are read from Brave's own release server;
# the ISO build installs from OUT_DIR. `toren update` uses --update, because no
# repository would bring the browser its security fixes; it never adds Brave to
# a machine that does not have it.
# TOREN_BRAVE_URL replaces the server's address (tests).
set -eu

URL=${TOREN_BRAVE_URL:-https://brave-browser-apt-release.s3.brave.com}
NAME=brave-browser
OUT=${1:?usage: build-brave.sh OUT_DIR | --update}
say() { echo "build-brave: $*"; }
die() { echo "build-brave: $*" >&2; exit 1; }

[ "$(uname -m)" = x86_64 ] || { say "skipped: Brave has no build for this machine here"; exit 0; }

installed=""
case $OUT in
--update)
	installed=$(xbps-query -p pkgver "$NAME" 2>/dev/null) || installed=""
	[ -n "$installed" ] || exit 0
	;;
-*) die "unknown option: $OUT" ;;
esac

TMP=$(mktemp -d "${TMPDIR:-/var/tmp}/toren-brave.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
trap 'exit 1' INT TERM

fetch() {
	curl -fsSL --proto '=https,file' --retry 2 --connect-timeout 15 --max-time "$1" -o "$3" "$URL/$2"
}

fetch 60 dists/stable/main/binary-amd64/Packages "$TMP/index" || die "Brave's release list could not be read"
newest=$(awk -v want="$NAME" '
	function done() { if (p == want && v && f && s) print v, f, s; p = v = f = s = "" }
	/^Package: /  { p = $2 }
	/^Version: /  { v = $2 }
	/^Filename: / { f = $2 }
	/^SHA256: /   { s = $2 }
	/^$/ { done() }
	END  { done() }' "$TMP/index" | sort -V | tail -n 1)
version=${newest%% *}
rest=${newest#* }
file=${rest% *}
sum=${rest##* }
case $version in "" | *[!0-9.]*) die "Brave's release list names no usable version" ;; esac
# The version of this packaging is the _N; raise it when the package changes.
PKGVER="$NAME-${version}_1"

if [ "$installed" = "$PKGVER" ]; then
	say "$NAME $version is up to date"
	exit 0
fi

say "downloading Brave $version"
fetch 900 "$file" "$TMP/brave.deb" || die "Brave $version could not be downloaded"
[ "$(sha256sum "$TMP/brave.deb" | cut -d' ' -f1)" = "$sum" ] || die "the downloaded Brave does not match its checksum"

mkdir "$TMP/deb" "$TMP/root"
if command -v dpkg-deb >/dev/null 2>&1; then
	dpkg-deb -x "$TMP/brave.deb" "$TMP/root"
else
	bsdtar -xf "$TMP/brave.deb" -C "$TMP/deb"
	bsdtar -xpf "$TMP"/deb/data.tar.* -C "$TMP/root"
fi
rm -rf "$TMP/brave.deb" "$TMP/deb"

app=$TMP/root/opt/brave.com/brave
[ -x "$app/brave" ] && [ -x "$app/brave-browser" ] || die "Brave $version is laid out in a way this script does not know"
# Debian's side of the package: its cron job adds an apt repository.
rm -rf "$TMP/root/etc" "$app/cron" "$app/apparmor.d" "$TMP/root/usr/share/gnome-control-center"
if [ -d "$TMP/root/usr/share/appdata" ]; then
	mv "$TMP/root/usr/share/appdata" "$TMP/root/usr/share/metainfo"
fi
# What Debian's install script would do: icons, and the short command names.
for size in 16 24 32 48 64 128 256; do
	icon=$app/product_logo_$size.png
	[ -f "$icon" ] || continue
	mkdir -p "$TMP/root/usr/share/icons/hicolor/${size}x$size/apps"
	cp "$icon" "$TMP/root/usr/share/icons/hicolor/${size}x$size/apps/brave-browser.png"
done
mkdir -p "$TMP/root/usr/bin"
for bin in brave-browser-stable brave-browser brave; do
	ln -sf /opt/brave.com/brave/brave-browser "$TMP/root/usr/bin/$bin"
done
# Chromium's fallback sandbox is setuid root, as in Void's chromium.
chmod 4755 "$app/chrome-sandbox"

case $OUT in
--*) repo=$TMP/repo ;;
*) repo=$OUT ;;
esac
mkdir -p "$repo"
repo=$(CDPATH='' cd -- "$repo" && pwd)
rm -f "$repo/$NAME"-[0-9]*.xbps
say "packaging Brave $version"
(
	cd "$repo"
	xbps-create -q -A x86_64 -n "$PKGVER" \
		-s "Brave: a web browser that blocks ads and trackers" \
		-m "Toren Linux <dev@torenlinux.dev>" \
		-l "MPL-2.0" \
		-H "https://brave.com" \
		-D "alsa-lib>=0 at-spi2-core>=0 at-spi2-atk>=0 atk>=0 cairo>=0 ca-certificates>=0 dbus-libs>=0 eudev-libudev>=0 expat>=0 glib>=0 gtk+3>=0 hicolor-icon-theme>=0 liberation-fonts-ttf>=0 libcups>=0 libgbm>=0 libgcc>=0 libX11>=0 libxcb>=0 libXcomposite>=0 libXdamage>=0 libXext>=0 libXfixes>=0 libxkbcommon>=0 libXrandr>=0 nspr>=0 nss>=0 pango>=0 vulkan-loader>=0 xdg-utils>=0" \
		"$TMP/root"
	xbps-rindex -a "$repo/$PKGVER.x86_64.xbps" >/dev/null
	xbps-rindex -r "$repo" >/dev/null
)
[ -s "$repo/$PKGVER.x86_64.xbps" ] || die "the package was not created"

case $OUT in
--*)
	rm -rf "$TMP/root"
	xbps-install -y -R "$repo" -S "$NAME" || xbps-install -y -R "$repo" "$NAME"
	say "installed Brave $version"
	;;
*) say "$PKGVER is in $repo" ;;
esac
