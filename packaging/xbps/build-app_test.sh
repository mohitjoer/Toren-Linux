#!/bin/sh
# Test that build-app.sh installs the published binary only when it is newer
# and intact. Needs no network: the release is a directory read over file://.
set -eu
[ "$(uname -m)" = x86_64 ] || { echo "build-app_test: skip, no binary for this machine"; exit 0; }
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT INT TERM
fail() { echo "build-app_test: $1" >&2; exit 1; }

# A copy with no checkout beside it, and no way to reach git or cargo.
mkdir -p "$t/repo/packaging/xbps" "$t/rel" "$t/bin"
cp "$here/build-app.sh" "$t/repo/packaging/xbps/"
for c in git cargo; do
	printf '#!/bin/sh\nexit 1\n' >"$t/bin/$c"
	chmod +x "$t/bin/$c"
done
unset TOREN_APP_SRC || true
run() {
	rm -rf "$t/out" "$t/stamp.new"
	PATH="$t/bin:$PATH" TOREN_APP_URL="file://$1" TOREN_APP_STAMP="$t/stamp" \
		sh "$t/repo/packaging/xbps/build-app.sh" "$app" "$t/out" >"$t/log" 2>&1
}

for app in yazi viewer connect; do
	rm -f "$t/stamp" "$t/rel"/*
	commit=0123456789abcdef0123456789abcdef01234567
	gz=$t/rel/toren-$app-$commit-x86_64.gz
	printf 'the binary\n' | gzip -c >"$gz"
	echo "$commit $(sha256sum "$gz" | cut -d' ' -f1)" >"$t/rel/toren-$app-x86_64.latest"

	run "$t/rel" || fail "a fresh install did not get the binary"
	[ "$(cat "$t/out/toren-$app")" = "the binary" ] && [ -x "$t/out/toren-$app" ] || fail "wrong binary"
	[ "$(cat "$t/stamp.new")" = "$commit" ] || fail "the commit was not recorded"

	echo "$commit" >"$t/stamp"
	run "$t/rel" || fail "an unchanged binary is not an error"
	[ ! -e "$t/out/toren-$app" ] || fail "an unchanged binary was downloaded again"

	echo 1111 >"$t/stamp"
	! run "$t/missing" || fail "an unreachable release was not reported"
	echo tampered >>"$gz"
	! run "$t/rel" || fail "a binary that does not match its checksum was accepted"
	[ ! -e "$t/out/toren-$app" ] && [ ! -e "$t/stamp.new" ] || fail "a bad download left files behind"
done
! sh "$t/repo/packaging/xbps/build-app.sh" nothing "$t/out" 2>/dev/null || fail "an unknown app was accepted"
echo "build-app_test: ok"
