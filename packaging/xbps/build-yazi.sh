#!/bin/sh
# Build toren-yazi (Toren Files, the default file manager) into a directory
# from a checkout, or from a shallow clone when no checkout is available.
#
# Usage: packaging/xbps/build-yazi.sh OUT_DIR [SRC]
#   OUT_DIR  directory the toren-yazi binary is written to
#   SRC      Toren-yazi checkout (default: $TOREN_YAZI_SRC, a checkout beside
#            this repository, or a fresh clone of Toren-Linux/Toren-yazi)
#
# TOREN_YAZI_STAMP names a file holding the commit that is installed. When a
# clone would give that same commit, nothing is built and the exit status is 0:
# the optimised build takes minutes, too long to repeat on every update. After
# a build from a clone, the new commit is written to $TOREN_YAZI_STAMP.new for
# the caller to move into place once the binary is installed.
#
# The ISO build and apply-repo.sh both call this, so the image and an installed
# machine get the same binary. It exits non-zero and writes no binary when no
# source can be found or built.
set -eu

OUT_DIR=${1:?usage: build-yazi.sh OUT_DIR [SRC]}
SRC=${2:-${TOREN_YAZI_SRC:-}}
STAMP=${TOREN_YAZI_STAMP:-}
URL=https://github.com/Toren-Linux/Toren-yazi.git
REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)

mkdir -p "$OUT_DIR"
OUT_DIR=$(CDPATH='' cd -- "$OUT_DIR" && pwd)

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT INT TERM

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
	if [ -n "$STAMP" ] && [ -s "$STAMP" ]; then
		latest=$(git ls-remote "$URL" HEAD 2>/dev/null | cut -f1) || latest=""
		if [ -n "$latest" ] && [ "$latest" = "$(cat "$STAMP")" ]; then
			echo "build-yazi: toren-yazi is unchanged since the last update"
			exit 0
		fi
	fi
	if git clone --depth 1 "$URL" "$TMP/yazi" >/dev/null 2>&1; then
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
if [ -n "$STAMP" ] && [ -n "$commit" ]; then
	printf '%s\n' "$commit" >"$STAMP.new"
fi
