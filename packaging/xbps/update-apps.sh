#!/bin/sh
# Bring Toren Files, Viewer, Connect, Assistant and tpm to the newest published
# version. They have repositories of their own, so a new version of one comes
# without a commit in this repository.
#
# Usage: packaging/xbps/update-apps.sh [ROOT]
#
# apply-repo.sh runs it, and `toren update` runs the installed copy
# (/usr/share/toren/packaging) when there is no new Toren to apply. A running
# system records the commit and the checksum of each app under /var/cache/toren, so
# one is downloaded only when it changed, or when something else replaced it: going
# back to an older Toren brings the programs of that time. TOREN_APP_CACHE replaces that directory; with
# a ROOT and without it nothing is recorded. Exits 1 when an app could not be
# brought up to date; the installed one is then unchanged.
set -eu

ROOT=${1:-}
ROOT=${ROOT%/}
CACHE=${TOREN_APP_CACHE:-}
[ -n "$CACHE" ] || [ -n "$ROOT" ] || CACHE=/var/cache/toren
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
bin=$ROOT/usr/bin
mkdir -p "$bin"
[ -z "$CACHE" ] || mkdir -p "$CACHE"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT INT TERM

rc=0
for app in yazi viewer connect assistant tpm; do
	name=toren-$app
	[ "$app" != tpm ] || name=tpm
	stamp=""
	if [ -n "$CACHE" ]; then
		stamp=$CACHE/$name.commit
		rm -f "$stamp.new"
		if [ ! -x "$bin/$name" ] || [ "${TOREN_FORCE_BUILD:-0}" = 1 ] ||
			[ "$(sha256sum <"$bin/$name")" != "$(cat "$CACHE/$name.sum" 2>/dev/null)" ]; then
			rm -f "$stamp"
		fi
	fi
	if ! TOREN_APP_STAMP=$stamp TOREN_APP_APK=$ROOT/usr/share/toren-connect/toren-connect.apk \
		sh "$here/build-app.sh" "$app" "$out"; then
		echo "update-apps: $name could not be downloaded or built; the installed one is unchanged" >&2
		rc=1
		continue
	fi
	[ -f "$out/$name" ] || continue
	# Replace by rename: a running program keeps its old file until it restarts.
	if install -m 0755 "$out/$name" "$bin/.$name.new" && mv -f "$bin/.$name.new" "$bin/$name"; then
		[ -z "$stamp" ] || [ ! -f "$stamp.new" ] || mv -f "$stamp.new" "$stamp"
		[ -z "$stamp" ] || sha256sum <"$bin/$name" >"$CACHE/$name.sum"
		echo "update-apps: updated $name"
	else
		echo "update-apps: $name could not be installed" >&2
		rc=1
	fi
done
exit "$rc"
