#!/bin/sh
# Toren's own programs, ready-made: `toren update` downloads them instead of
# compiling them on the machine.
#
# Usage: packaging/xbps/tools.sh id
#        packaging/xbps/tools.sh paths
#        packaging/xbps/tools.sh pack STAGE OUT_DIR
#        packaging/xbps/tools.sh fetch OUT_DIR
#
#   id     names the Rust sources of this checkout. Two commits with the same
#          sources have the same id, so a change to the desktop alone needs no
#          new programs, and a clone without history can compute it.
#   paths  what the id is made of
#   pack   (CI) puts the programs of STAGE into OUT_DIR/ID.tar.zst and signs it
#          with XBPS_SIGNING_KEY. Bundles of earlier sources, and always the ones
#          `main` has, are taken over from TOREN_TOOLS_URL.
#   fetch  (a machine) downloads the bundle of this checkout, checks that Toren's
#          key signed it, and puts the programs in OUT_DIR. Exits 1 and leaves
#          OUT_DIR empty when there is none that fits; the caller then compiles.
set -eu

REPO=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
URL=${TOREN_TOOLS_URL:-https://mohitjoer.github.io/Toren-Linux/tools}
PATHS="Cargo.toml Cargo.lock rust-toolchain.toml desktop system/hardware/Cargo.toml system/hardware/src system/plymouth/toren/logo.png"
TOOLS="toren toren-sysd toren-userd toren-hubd toren-shell toren-wallpaper tpm toren-agent toren-store"
KEEP=6

git_() { git -c safe.directory='*' -C "$REPO" "$@"; }
say() { echo "tools: $*" >&2; }

id_of() { # COMMIT
	git_ rev-parse --verify --quiet "$1^{commit}" >/dev/null || return 1
	# shellcheck disable=SC2086 # a list of paths
	git_ ls-tree "$1" -- $PATHS | sha256sum | cut -c1-32
}

case ${1:-} in
id) id_of HEAD ;;
paths) echo "$PATHS" ;;
pack)
	STAGE=${2:?usage: tools.sh pack STAGE OUT_DIR}
	OUT=${3:?usage: tools.sh pack STAGE OUT_DIR}
	id=$(id_of HEAD)
	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT INT TERM
	mkdir -p "$OUT" "$tmp/in"
	for t in $TOOLS toren-prowl; do cp "$STAGE/usr/bin/$t" "$tmp/in/$t"; done
	echo "$id" >"$tmp/in/id"
	cp "$STAGE/usr/share/toren/prowl-commit" "$tmp/in/prowl-commit" 2>/dev/null || : >"$tmp/in/prowl-commit"
	tar -C "$tmp/in" --owner=0 --group=0 --mode=0755 -cf - . | zstd -q -19 -T0 -o "$OUT/$id.tar.zst" -f
	if [ -n "${XBPS_SIGNING_KEY:-}" ]; then
		openssl dgst -sha256 -sign "$XBPS_SIGNING_KEY" -out "$OUT/$id.tar.zst.sig" "$OUT/$id.tar.zst"
	else
		say "XBPS_SIGNING_KEY is not set; the bundle is unsigned and no machine takes it"
	fi
	echo "$id" >"$tmp/index"
	main=$(id_of origin/main || true)
	curl -fsSL -m 30 "$URL/index" >"$tmp/old" 2>/dev/null || : >"$tmp/old"
	n=1
	for old in $main $(cat "$tmp/old"); do
		case $old in *[!0-9a-f]*) continue ;; esac
		! grep -qx "$old" "$tmp/index" || continue
		[ "$n" -lt "$KEEP" ] || break
		if curl -fsSL -m 120 -o "$OUT/$old.tar.zst" "$URL/$old.tar.zst" 2>/dev/null &&
			curl -fsSL -m 30 -o "$OUT/$old.tar.zst.sig" "$URL/$old.tar.zst.sig" 2>/dev/null; then
			echo "$old" >>"$tmp/index"
			n=$((n + 1))
		else
			rm -f "$OUT/$old.tar.zst" "$OUT/$old.tar.zst.sig"
		fi
	done
	cp "$tmp/index" "$OUT/index"
	say "packed $id, with $((n - 1)) earlier"
	;;
fetch)
	OUT=${2:?usage: tools.sh fetch OUT_DIR}
	[ "$(uname -m)" = x86_64 ] || exit 1
	for t in curl openssl zstd tar; do
		command -v "$t" >/dev/null 2>&1 || { say "$t is not installed"; exit 1; }
	done
	# Sources changed by hand are nobody's bundle.
	# shellcheck disable=SC2086
	[ -z "$(git_ status --porcelain -- $PATHS 2>/dev/null)" ] || { say "the sources here were changed; compiling them"; exit 1; }
	id=$(id_of HEAD) || exit 1
	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT INT TERM
	b=$tmp/bundle.tar.zst
	if ! curl -fsSL --connect-timeout 15 -m 600 -o "$b.sig" "$URL/$id.tar.zst.sig" 2>/dev/null ||
		! curl -fsSL --connect-timeout 15 -m 600 -o "$b" "$URL/$id.tar.zst" 2>/dev/null; then
		say "no ready-made programs for this version yet"
		exit 1
	fi
	signed=0
	for key in "$REPO"/system/xbps-keys/*.plist; do
		[ -f "$key" ] || continue
		tr -d ' \t\n' <"$key" | sed -n 's/.*<key>public-key<\/key><data>\([^<]*\)<\/data>.*/\1/p' | base64 -d >"$tmp/key.pem" 2>/dev/null || continue
		if openssl dgst -sha256 -verify "$tmp/key.pem" -signature "$b.sig" "$b" >/dev/null 2>&1; then signed=1; break; fi
	done
	[ "$signed" = 1 ] || { say "the downloaded programs are not signed with Toren's key; not using them"; exit 1; }
	mkdir "$tmp/x"
	zstd -q -d -c "$b" | tar -C "$tmp/x" --no-same-owner -xf -
	[ "$(cat "$tmp/x/id" 2>/dev/null)" = "$id" ] || { say "the downloaded programs are for another version; not using them"; exit 1; }
	for t in $TOOLS; do
		if [ ! -f "$tmp/x/$t" ] || [ -L "$tmp/x/$t" ]; then say "the download has no $t"; exit 1; fi
	done
	# A library this machine does not have shows here, not after the update.
	"$tmp/x/toren" version >/dev/null 2>&1 || { say "the downloaded programs do not run here"; exit 1; }
	mkdir -p "$OUT"
	for t in $TOOLS toren-prowl prowl-commit; do
		[ ! -f "$tmp/x/$t" ] || cp "$tmp/x/$t" "$OUT/$t"
	done
	;;
*)
	echo "usage: tools.sh id | paths | pack STAGE OUT_DIR | fetch OUT_DIR" >&2
	exit 2
	;;
esac
