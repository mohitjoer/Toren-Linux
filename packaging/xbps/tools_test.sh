#!/bin/sh
# tools.sh: a machine takes the ready-made programs only when they were made from
# its sources and signed with its key.
set -eu
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT INT TERM
fail() { echo "tools_test: $*" >&2; exit 1; }

key() { # NAME: a key pair, the public half as xbps keeps it
	openssl genrsa -out "$T/$1.pem" 2048 2>/dev/null
	openssl rsa -in "$T/$1.pem" -pubout 2>/dev/null | base64 | sed 's/^/\t/' >"$T/$1.b64"
	{ printf '<plist version="1.0">\n<dict>\n\t<key>public-key</key>\n\t<data>'; cat "$T/$1.b64"; printf '\t</data>\n</dict>\n</plist>\n'; } >"$T/$1.plist"
}
key good
key other

R=$T/repo
mkdir -p "$R/packaging/xbps" "$R/system/xbps-keys" "$R/desktop" "$R/shell"
cp "$HERE/tools.sh" "$R/packaging/xbps/"
cp "$T/good.plist" "$R/system/xbps-keys/"
echo one >"$R/desktop/main.rs"
g() { git -C "$R" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
g init -q
g add -A
g commit -qm one
tools() { TOREN_TOOLS_URL="file://$T/site" sh "$R/packaging/xbps/tools.sh" "$@"; }

mkdir -p "$T/stage/usr/bin" "$T/stage/usr/share/toren"
for b in toren toren-sysd toren-userd toren-hubd toren-shell toren-wallpaper tpm toren-agent toren-store toren-prowl; do
	printf '#!/bin/sh\necho %s one\n' "$b" >"$T/stage/usr/bin/$b"
	chmod +x "$T/stage/usr/bin/$b"
done
echo abc >"$T/stage/usr/share/toren/prowl-commit"
pack() { rm -rf "$T/new"; XBPS_SIGNING_KEY="$T/$1.pem" tools pack "$T/stage" "$T/new" 2>/dev/null; rm -rf "$T/site"; mv "$T/new" "$T/site"; }
takes() { rm -rf "$T/out"; tools fetch "$T/out" 2>"$T/err"; }

one=$(tools id)
pack good
takes || fail "a signed bundle of the same sources was refused: $(cat "$T/err")"
[ "$("$T/out/toren-store")" = "toren-store one" ] && [ "$(cat "$T/out/prowl-commit")" = abc ] || fail "the programs are not the packed ones"

# The desktop's own files are not in the id; the sources are.
echo x >"$R/shell/a.qml"; g add -A; g commit -qm ui
[ "$(tools id)" = "$one" ] || fail "a change to the desktop asks for new programs"
echo two >"$R/desktop/main.rs"
! takes || fail "sources changed by hand got ready-made programs"
g commit -qam two
[ "$(tools id)" != "$one" ] || fail "changed sources have the same id"
! takes || fail "a bundle of older sources was taken"

# Earlier bundles stay, so a machine that is a few commits behind finds its own.
pack good
g checkout -q HEAD~1
takes || fail "the earlier bundle was not kept"
g checkout -q -

# What must be refused
two=$(tools id)
cp "$T/site/$one.tar.zst" "$T/site/$two.tar.zst"; cp "$T/site/$one.tar.zst.sig" "$T/site/$two.tar.zst.sig"
! takes || fail "a signed bundle of other sources was taken"
pack good
printf x >>"$T/site/$two.tar.zst"
! takes || fail "a changed bundle was taken"
pack other
! takes || fail "a bundle signed with another key was taken"
[ ! -e "$T/out/toren" ] || fail "programs were left behind after a refusal"
rm "$T/site/$two.tar.zst.sig"
! takes || fail "an unsigned bundle was taken"
printf '#!/bin/sh\nexit 127\n' >"$T/stage/usr/bin/toren"
pack good
! takes || fail "programs that do not run here were taken"
echo "tools_test: ok"
