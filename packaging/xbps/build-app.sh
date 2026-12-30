#!/bin/sh
# Put one of Toren's own programs into a directory: the published Linux
# binary, or a build from source.
#
# Usage: packaging/xbps/build-app.sh APP OUT_DIR [SRC]
#   APP      yazi (Toren Files), viewer (Toren Viewer), connect (the phone
#            service), assistant (Toren Assistant) or tpm (the package manager)
#   OUT_DIR  directory the binary is written to: toren-APP, or tpm
#   SRC      Toren-APP checkout to build instead of downloading (default:
#            $TOREN_APP_SRC, or a checkout beside this repository)
#
# With no checkout, the binary its repository in Toren-Linux publishes for x86_64 is
# downloaded and its checksum verified, so nobody fetches the whole repository.
# TOREN_APP_URL replaces the address it is downloaded from.
#
# TOREN_APP_STAMP names a file holding the commit that is installed. When the
# published binary is that commit, nothing is downloaded and the exit status is
# 0. After a download, the new commit is written to $TOREN_APP_STAMP.new for
# the caller to move into place once the binary is installed.
#
# TOREN_APP_APK, for connect, names the file to keep the unsigned Android app in,
# which toren-connect makes into an app for its own computer. It is downloaded
# when it changed; without it only the phone page of Settings lacks something.
#
# Only when the download fails and no installed commit is recorded is the
# source cloned and built. The ISO build and apply-repo.sh both call this. It
# exits non-zero and writes no binary when it cannot get one.
set -eu

APP=${1:?usage: build-app.sh APP OUT_DIR [SRC]}
OUT_DIR=${2:?usage: build-app.sh APP OUT_DIR [SRC]}
SRC=${3:-${TOREN_APP_SRC:-}}
# CRATE is the cargo package, MANIFEST the file that tells its checkout, and
# WORKSPACE the folder of the checkout that cargo runs in
WORKSPACE=.
BIN=toren-$APP NAME=Toren-$APP
case $APP in
yazi) CRATE=yazi-gui MANIFEST=yazi-gui/Cargo.toml ;;
viewer) CRATE=toren-viewer MANIFEST=src/player.rs ;;
connect) CRATE=toren-connect MANIFEST=pc/Cargo.toml WORKSPACE=pc ;;
assistant) CRATE=toren-assistant MANIFEST=panel/Chat.qml ;;
tpm) CRATE=tpm MANIFEST=src/fetch.rs BIN=tpm NAME=tpm ;;
*) echo "build-app: unknown app: $APP" >&2; exit 2 ;;
esac
STAMP=${TOREN_APP_STAMP:-}
GIT_URL=https://github.com/Toren-Linux/$NAME.git
URL=${TOREN_APP_URL:-https://github.com/Toren-Linux/$NAME/releases/download/toren-linux}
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
	fetch 30 "$BIN-x86_64.latest" "$TMP/latest" || return 1
	read -r commit sum <"$TMP/latest" || return 1
	case $commit in "" | *[!0-9a-f]*) return 1 ;; esac
	if [ "$commit" = "$installed" ]; then
		echo "build-app: $BIN is unchanged since the last update"
		return 0
	fi
	fetch 300 "$BIN-$commit-x86_64.gz" "$TMP/app.gz" || return 1
	if [ "$(sha256sum "$TMP/app.gz" | cut -d' ' -f1)" != "$sum" ]; then
		echo "build-app: the downloaded $BIN does not match its checksum" >&2
		return 1
	fi
	gzip -dc "$TMP/app.gz" >"$TMP/$BIN" || return 1
	chmod 0755 "$TMP/$BIN"
	cp "$TMP/$BIN" "$OUT_DIR/$BIN" || return 1
	record "$commit"
	echo "build-app: downloaded $BIN $commit"
}

phone_app() {
	fetch 30 "$BIN-app.latest" "$TMP/app.latest" || return 1
	read -r commit sum <"$TMP/app.latest" || return 1
	case $commit in "" | *[!0-9a-f]*) return 1 ;; esac
	[ ! -f "$1" ] || [ "$(sha256sum "$1" | cut -d' ' -f1)" != "$sum" ] || return 0
	fetch 300 "$BIN-$commit.apk" "$TMP/app.apk" || return 1
	if [ "$(sha256sum "$TMP/app.apk" | cut -d' ' -f1)" != "$sum" ]; then
		echo "build-app: the downloaded Android app does not match its checksum" >&2
		return 1
	fi
	mkdir -p "$(dirname "$1")"
	install -m 0644 "$TMP/app.apk" "$1.new" && mv -f "$1.new" "$1" || return 1
	echo "build-app: downloaded the Android app $commit"
}
if [ "$APP" = connect ] && [ -n "${TOREN_APP_APK:-}" ]; then
	phone_app "$TOREN_APP_APK" || echo "build-app: could not download the Android app; phones cannot be added until the next update" >&2
fi

if [ -z "$SRC" ]; then
	for cand in "$REPO_ROOT/../Toren-$APP" "$REPO_ROOT/../toren-$APP"; do
		if [ -f "$cand/$MANIFEST" ]; then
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
		echo "build-app: could not download $BIN" >&2
		exit 1
	fi
	echo "build-app: no published $BIN could be downloaded; building it from source" >&2
	if git clone --depth 1 "$GIT_URL" "$TMP/src" >/dev/null 2>&1; then
		SRC=$TMP/src
		commit=$(git -C "$SRC" rev-parse HEAD)
	fi
fi

if [ -z "$SRC" ] || [ ! -f "$SRC/$MANIFEST" ]; then
	echo "build-app: no $BIN source (set TOREN_APP_SRC or keep a checkout beside this one)" >&2
	exit 1
fi
SRC=$(CDPATH='' cd -- "$SRC" && pwd)

echo "build-app: building $BIN from $SRC"
cargo build --release --locked -p "$CRATE" --manifest-path "$SRC/$WORKSPACE/Cargo.toml" --target-dir "$TMP/target"
cp "$TMP/target/release/$BIN" "$OUT_DIR/$BIN"
if [ -n "$commit" ]; then
	record "$commit"
fi
