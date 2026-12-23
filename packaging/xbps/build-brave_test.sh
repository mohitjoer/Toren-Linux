#!/bin/sh
# Test build-brave.sh with a stand-in release read over file://: the newest
# version is chosen, Debian's extras are dropped, and a bad checksum is refused.
set -eu
[ "$(uname -m)" = x86_64 ] || { echo "build-brave_test: skip, no Brave for this machine"; exit 0; }
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT INT TERM
fail() { echo "build-brave_test: $1" >&2; cat "$t/log" >&2 2>/dev/null || true; exit 1; }

# dpkg-deb unpacks the "release" (a tar), and the xbps tools note what they got.
mkdir -p "$t/bin" "$t/rel/dists/stable/main/binary-amd64" "$t/rel/pool" "$t/src/opt/brave.com/brave/cron" "$t/src/etc/cron.daily"
cat >"$t/bin/dpkg-deb" <<'S'
#!/bin/sh
tar -xf "$2" -C "$3"
S
cat >"$t/bin/xbps-create" <<'S'
#!/bin/sh
while [ $# -gt 1 ]; do [ "$1" != -n ] || name=$2; shift; done
(cd "$1" && find . | sort) >"$name.x86_64.xbps"
S
cat >"$t/bin/xbps-query" <<'S'
#!/bin/sh
[ -n "${FAKE_INSTALLED:-}" ] && echo "$FAKE_INSTALLED"
S
printf '#!/bin/sh\nexit 0\n' >"$t/bin/xbps-rindex"
printf '#!/bin/sh\necho "$*" >>"%s/installs"\n' "$t" >"$t/bin/xbps-install"
chmod +x "$t/bin"/*

for f in brave brave-browser chrome-sandbox; do
	echo x >"$t/src/opt/brave.com/brave/$f"
	chmod +x "$t/src/opt/brave.com/brave/$f"
done
echo png >"$t/src/opt/brave.com/brave/product_logo_48.png"
echo apt >"$t/src/etc/cron.daily/brave-browser"
tar -cf "$t/rel/pool/new.deb" -C "$t/src" .
sum=$(sha256sum "$t/rel/pool/new.deb" | cut -d' ' -f1)
cat >"$t/rel/dists/stable/main/binary-amd64/Packages" <<EOF
Package: brave-browser
Version: 1.9.200
Filename: pool/old.deb
SHA256: 0000

Package: brave-keyring
Version: 9.9
Filename: pool/none.deb
SHA256: 0000

Package: brave-browser
Version: 1.101.7
Filename: pool/new.deb
SHA256: $sum
EOF
run() { PATH="$t/bin:$PATH" TMPDIR="$t" TOREN_BRAVE_URL="file://$t/rel" sh "$here/build-brave.sh" "$1" >"$t/log" 2>&1; }

run "$t/out" || fail "the package was not built"
pkg=$t/out/brave-browser-1.101.7_1.x86_64.xbps
[ -s "$pkg" ] || fail "the newest version was not chosen"
for f in ./usr/bin/brave-browser ./usr/bin/brave ./usr/share/icons/hicolor/48x48/apps/brave-browser.png; do
	grep -qxF "$f" "$pkg" || fail "$f is not in the package"
done
! grep -q '^\./etc\|/cron' "$pkg" || fail "Debian's cron job is in the package"

run --update || fail "--update without Brave is not an error"
[ ! -e "$t/installs" ] || fail "--update installed a Brave that was not there"
FAKE_INSTALLED=brave-browser-1.101.7_1 run --update || fail "a current Brave is not an error"
[ ! -e "$t/installs" ] || fail "a current Brave was installed again"
FAKE_INSTALLED=brave-browser-1.9.200_1 run --update || fail "an older Brave was not updated"
grep -q brave-browser "$t/installs" || fail "the newer Brave was not installed"

rm -rf "$t/out"
echo tampered >>"$t/rel/pool/new.deb"
! run "$t/out" || fail "a download that does not match its checksum was accepted"
[ ! -e "$t/out" ] || fail "a bad download left files behind"
[ -z "$(find "$t" -maxdepth 1 -name 'toren-brave.*')" ] || fail "temporary files were left behind"
echo "build-brave_test: ok"
