#!/bin/sh
# Build toren-prowl into a directory from a checkout, or from a shallow clone
# when no checkout is available.
#
# Usage: packaging/xbps/build-prowl.sh OUT_DIR [SRC]
#   OUT_DIR  directory the toren-prowl binary is written to
#   SRC      prowl checkout (default: $TOREN_PROWL_SRC, a checkout beside this
#            repository, or a fresh clone of Toren-Linux/Toren-prowl)
#
# The ISO build and apply-repo.sh both call this, so the image and an installed
# machine get the same binary. It exits non-zero and writes nothing when no
# source can be found or built; the caller decides whether that is fatal (the
# package build needs the binary) or keeps what is installed (an update).
set -eu

OUT_DIR=${1:?usage: build-prowl.sh OUT_DIR [SRC]}
SRC=${2:-}
REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)

mkdir -p "$OUT_DIR"
OUT_DIR=$(CDPATH='' cd -- "$OUT_DIR" && pwd)

TMP=""
trap 'rm -rf "$TMP"' EXIT INT TERM

if [ -z "$SRC" ]; then
	SRC=${TOREN_PROWL_SRC:-}
fi
if [ -z "$SRC" ]; then
	for cand in "$REPO_ROOT/../Toren-prowl" "$REPO_ROOT/../toren-prowl" "$REPO_ROOT/../prowl"; do
		if [ -d "$cand/cmd/toren-prowl" ]; then
			SRC=$cand
			break
		fi
	done
fi
if [ -z "$SRC" ]; then
	TMP=$(mktemp -d)
	if git clone --depth 1 https://github.com/Toren-Linux/Toren-prowl.git "$TMP/prowl" >/dev/null 2>&1; then
		SRC=$TMP/prowl
	fi
fi

if [ -z "$SRC" ] || [ ! -d "$SRC/cmd/toren-prowl" ]; then
	echo "build-prowl: no toren-prowl source (set TOREN_PROWL_SRC or keep a checkout beside this one)" >&2
	exit 1
fi

echo "build-prowl: building toren-prowl from $SRC"
(
	cd "$SRC"
	CGO_ENABLED=0 GOWORK=off GOFLAGS="-buildvcs=false" \
		go build -trimpath -ldflags="-s -w" -o "$OUT_DIR/toren-prowl" ./cmd/toren-prowl
)
