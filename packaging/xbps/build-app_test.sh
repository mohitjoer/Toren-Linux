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

for app in yazi viewer connect assistant tpm; do
	bin=toren-$app
	[ "$app" != tpm ] || bin=tpm
	rm -f "$t/stamp" "$t/rel"/*
	commit=0123456789abcdef0123456789abcdef01234567
	gz=$t/rel/$bin-$commit-x86_64.gz
	printf 'the binary\n' | gzip -c >"$gz"
	echo "$commit $(sha256sum "$gz" | cut -d' ' -f1)" >"$t/rel/$bin-x86_64.latest"

	run "$t/rel" || fail "a fresh install did not get the binary"
	[ "$(cat "$t/out/$bin")" = "the binary" ] && [ -x "$t/out/$bin" ] || fail "wrong binary"
	[ "$(cat "$t/stamp.new")" = "$commit" ] || fail "the commit was not recorded"

	echo "$commit" >"$t/stamp"
	run "$t/rel" || fail "an unchanged binary is not an error"
	[ ! -e "$t/out/$bin" ] || fail "an unchanged binary was downloaded again"

	echo 1111 >"$t/stamp"
	! run "$t/missing" || fail "an unreachable release was not reported"
	echo tampered >>"$gz"
	! run "$t/rel" || fail "a binary that does not match its checksum was accepted"
	[ ! -e "$t/out/$bin" ] && [ ! -e "$t/stamp.new" ] || fail "a bad download left files behind"
done

# the Android app comes along, once, and only an intact one
app=connect
export TOREN_APP_APK="$t/share/toren-connect.apk"
rm -f "$t/stamp" "$t/rel"/*
printf 'the binary\n' | gzip -c >"$t/rel/toren-connect-$commit-x86_64.gz"
echo "$commit $(sha256sum "$t/rel/toren-connect-$commit-x86_64.gz" | cut -d' ' -f1)" >"$t/rel/toren-connect-x86_64.latest"
echo "the app" >"$t/rel/toren-connect-$commit.apk"
echo "$commit $(sha256sum "$t/rel/toren-connect-$commit.apk" | cut -d' ' -f1)" >"$t/rel/toren-connect-app.latest"
run "$t/rel" && [ "$(cat "$TOREN_APP_APK")" = "the app" ] || fail "the Android app was not installed"
echo "$commit" >"$t/stamp"
run "$t/rel" || fail "an unchanged Android app is not an error"
! grep -q "downloaded the Android app" "$t/log" || fail "an unchanged Android app was downloaded again"
echo "tampered" >"$t/rel/toren-connect-$commit.apk"
echo "old" >"$TOREN_APP_APK"
run "$t/rel" || fail "a missing Android app must not stop the update"
[ "$(cat "$TOREN_APP_APK")" = old ] || fail "an Android app that does not match its checksum was installed"
[ ! -e "$t/out/toren-connect.apk" ] || fail "the Android app is not a program"
unset TOREN_APP_APK
! sh "$t/repo/packaging/xbps/build-app.sh" nothing "$t/out" 2>/dev/null || fail "an unknown app was accepted"
echo "build-app_test: ok"
