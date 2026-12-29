#!/bin/sh
# Test that update-apps.sh installs a new app, leaves a current one alone, and
# keeps the installed one when a download fails. Needs no network.
set -eu
[ "$(uname -m)" = x86_64 ] || { echo "update-apps_test: skip, no binaries for this machine"; exit 0; }
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT INT TERM
fail() { echo "update-apps_test: $1" >&2; cat "$t/log" >&2; exit 1; }

# laid out as on an installed system, with no way to reach git or cargo
s=$t/root/usr/share/toren/packaging
mkdir -p "$s" "$t/rel" "$t/bin"
cp "$here/build-app.sh" "$here/update-apps.sh" "$s/"
for c in git cargo; do
	printf '#!/bin/sh\nexit 1\n' >"$t/bin/$c"
	chmod +x "$t/bin/$c"
done
unset TOREN_APP_SRC TOREN_FORCE_BUILD || true
run() {
	PATH="$t/bin:$PATH" TOREN_APP_URL="file://$t/rel" TOREN_APP_CACHE="$t/cache" \
		sh "$s/update-apps.sh" "$t/root" >"$t/log" 2>&1
}
name() { [ "$1" = tpm ] && echo tpm || echo "toren-$1"; }
publish() { # APP COMMIT TEXT
	gz=$t/rel/$(name "$1")-$2-x86_64.gz
	echo "$3" | gzip -c >"$gz"
	echo "$2 $(sha256sum "$gz" | cut -d' ' -f1)" >"$t/rel/$(name "$1")-x86_64.latest"
}
has() { [ "$(cat "$t/root/usr/bin/$(name "$1")")" = "$2" ] || fail "$(name "$1") is not '$2'"; }

for a in yazi viewer connect assistant tpm; do publish "$a" aaaa one; done
# the tpm that used to come with Toren is replaced, not taken for the new one
mkdir -p "$t/root/usr/bin"
echo old >"$t/root/usr/bin/tpm"
chmod +x "$t/root/usr/bin/tpm"
run || fail "the apps were not installed"
for a in yazi viewer connect assistant tpm; do has "$a" one; done
[ -x "$t/root/usr/bin/toren-assistant" ] || fail "not a program"

run || fail "nothing to do is not an error"
! grep -q "updated" "$t/log" || fail "a current app was installed again"

publish assistant bbbb two
run || fail "the new version was not installed"
has assistant two
has viewer one
[ "$(grep -c "updated" "$t/log")" = 1 ] || fail "more than the new app was installed"

publish assistant cccc three
echo tampered >>"$t/rel/toren-assistant-cccc-x86_64.gz"
publish viewer cccc three
! run || fail "a bad download was not reported"
has assistant two
grep -q bbbb "$t/cache/toren-assistant.commit" || fail "a bad download was recorded"
publish assistant cccc three
run && has assistant three || fail "it was not tried again"

rm "$t/root/usr/bin/toren-viewer"
run && has viewer three || fail "a missing app was not put back"

echo "from an older Toren" >"$t/root/usr/bin/tpm"
run && has tpm one || fail "an app that was replaced by something else was not put back"
[ "$(grep -c "updated" "$t/log")" = 1 ] || fail "more than the replaced app was installed"
echo "update-apps_test: ok"
