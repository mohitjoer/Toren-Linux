#!/bin/sh
# Put toren-yazi (Toren Files, the default file manager) into a directory:
# the published Linux binary, or a build from source.
#
# Usage: packaging/xbps/build-yazi.sh OUT_DIR [SRC]
#   OUT_DIR  directory the toren-yazi binary is written to
#   SRC      Toren-yazi checkout to build instead of downloading (default:
#            $TOREN_YAZI_SRC, or a checkout beside this repository)
#
# With no checkout, the binary Toren-Linux/Toren-yazi publishes for x86_64 is
# downloaded and its checksum verified, so nobody fetches the whole repository.
# TOREN_YAZI_URL replaces the address it is downloaded from.
#
# TOREN_YAZI_STAMP names a file holding the commit that is installed. When the
# published binary is that commit, nothing is downloaded and the exit status is
# 0. After a download, the new commit is written to $TOREN_YAZI_STAMP.new for
# the caller to move into place once the binary is installed.
#
# Only when the download fails and no installed commit is recorded is the
# source cloned and built. The ISO build and apply-repo.sh both call this. It
# exits non-zero and writes no binary when it cannot get one.
set -eu

OUT_DIR=${1:?usage: build-yazi.sh OUT_DIR [SRC]}
SRC=${2:-${TOREN_YAZI_SRC:-}}
STAMP=${TOREN_YAZI_STAMP:-}
GIT_URL=https://github.com/Toren-Linux/Toren-yazi.git
URL=${TOREN_YAZI_URL:-https://github.com/Toren-Linux/Toren-yazi/releases/download/toren-linux}
REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)

mkdir -p "$OUT_DIR"
OUT_DIR=$(CDPATH='' cd -- "$OUT_DIR" && pwd)

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT INT TERM

installed=""
if [ -n "$STAMP" ] && [ -s "$STAMP" ]; then
	installed=$(cat "$STAMP")
fi

record() {
	[ -z "$STAMP" ] || printf '%s\n' "$1" >"$STAMP.new"
}

fetch() {
	curl -fsSL --proto '=https,file' --retry 2 --connect-timeout 15 --max-time "$1" -o "$3" "$URL/$2"
}

# 0: the binary is in OUT_DIR, or the installed one is current. 1: no download.
download() {
	[ "$(uname -m)" = x86_64 ] && command -v curl >/dev/null 2>&1 || return 1
	fetch 30 toren-yazi-x86_64.latest "$TMP/latest" || return 1
	read -r commit sum <"$TMP/latest" || return 1
	case $commit in "" | *[!0-9a-f]*) return 1 ;; esac
	if [ "$commit" = "$installed" ]; then
		echo "build-yazi: toren-yazi is unchanged since the last update"
		return 0
	fi
	fetch 300 "toren-yazi-$commit-x86_64.gz" "$TMP/yazi.gz" || return 1
	if [ "$(sha256sum "$TMP/yazi.gz" | cut -d' ' -f1)" != "$sum" ]; then
		echo "build-yazi: the downloaded toren-yazi does not match its checksum" >&2
		return 1
	fi
	gzip -dc "$TMP/yazi.gz" >"$TMP/toren-yazi" || return 1
	chmod 0755 "$TMP/toren-yazi"
	cp "$TMP/toren-yazi" "$OUT_DIR/toren-yazi" || return 1
	record "$commit"
	echo "build-yazi: downloaded toren-yazi $commit"
}

if [ -z "$SRC" ]; then
	for cand in "$REPO_ROOT/../Toren-yazi" "$REPO_ROOT/../toren-yazi"; do
		if [ -f "$cand/yazi-gui/Cargo.toml" ]; then
			SRC=$cand
			break
		fi
	done
fi

commit=""
if [ -z "$SRC" ]; then
	if download; then
		exit 0
	fi
	if [ -n "$installed" ]; then
		echo "build-yazi: could not download toren-yazi" >&2
		exit 1
	fi
	echo "build-yazi: no published toren-yazi could be downloaded; building it from source" >&2
	if git clone --depth 1 "$GIT_URL" "$TMP/yazi" >/dev/null 2>&1; then
		SRC=$TMP/yazi
		commit=$(git -C "$SRC" rev-parse HEAD)
	fi
fi

if [ -z "$SRC" ] || [ ! -f "$SRC/yazi-gui/Cargo.toml" ]; then
	echo "build-yazi: no toren-yazi source (set TOREN_YAZI_SRC or keep a checkout beside this one)" >&2
	exit 1
fi
SRC=$(CDPATH='' cd -- "$SRC" && pwd)

echo "build-yazi: building toren-yazi from $SRC"
cargo build --release --locked -p yazi-gui --manifest-path "$SRC/Cargo.toml" --target-dir "$TMP/target"
cp "$TMP/target/release/toren-yazi" "$OUT_DIR/toren-yazi"
if [ -n "$commit" ]; then
	record "$commit"
fi
