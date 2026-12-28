#!/bin/sh
# toren-wifi-login against a stand-in nmcli: the password stays off the command
# line and arrives whole, and only a login that works is kept.
set -eu
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT INT TERM
fail() { echo "wifi_login_test: $*" >&2; cat "$T/log" >&2; exit 1; }
mkdir "$T/bin"
cat >"$T/bin/nmcli" <<'N'
#!/bin/sh
echo "$*" >>"$LOG"
case "$*" in
"-t -f UUID,TYPE connection show") echo "11111111-1111-1111-1111-111111111111:802-11-wireless"; echo "22222222-2222-2222-2222-222222222222:802-11-wireless"; echo "33333333-3333-3333-3333-333333333333:ethernet" ;;
"-e no -g 802-11-wireless.ssid"*1111) echo "Uni Net" ;;
"-e no -g 802-11-wireless.ssid"*2222) echo "Home" ;;
"-g 802-11-wireless-security.key-mgmt"*) echo wpa-eap ;;
"connection add"*) echo "Connection 'Uni Net' (99999999-9999-9999-9999-999999999999) successfully added." ;;
*"connection up"*) cat >"$LOG.secret"; [ -z "${REFUSE:-}" ] || { echo "Error: Connection activation failed: ($REFUSE)" >&2; exit 4; } ;;
esac
N
chmod +x "$T/bin/nmcli"
LOG=$T/log; export LOG
PATH="$T/bin:$PATH"
run() { : >"$LOG"; rc=0; printf '%s\n' "$PW" | sh "$HERE/toren-wifi-login" "$@" 2>/dev/null || rc=$?; }

PW=' a\b:c "d" '
run "Uni Net" me@uni.edu peap radius.uni.edu
[ "$rc" = 0 ] || fail "a login that works exits $rc"
! grep -qF 'a\b' "$LOG" || fail "the password is on a command line"
grep -qxF '802-1x.password:\040a\134b:c\040"d"\040' "$LOG.secret" || fail "the password is not passed on whole"
grep -q '802-1x.eap peap 802-1x.phase2-auth mschapv2 .*system-ca-certs yes 802-1x.domain-suffix-match radius.uni.edu' "$LOG" || fail "the server is not checked"
grep -q 'delete uuid 11111111' "$LOG" || fail "the old login of this network stays"
! grep -qE 'delete uuid (2222|3333|9999)' "$LOG" || fail "something else was deleted"

run "Uni Net" me ttls
grep -q '802-1x.eap ttls 802-1x.phase2-auth pap' "$LOG" && ! grep -q domain-suffix "$LOG" || fail "TTLS is not set up"

REFUSE="Secrets were required, but not provided."; export REFUSE
run "Uni Net" me
[ "$rc" = 2 ] || fail "a refused password exits $rc"
grep -q 'delete uuid 99999999' "$LOG" && ! grep -q 'delete uuid 1111' "$LOG" || fail "a refused login is kept, or the old one lost"
REFUSE="IP configuration could not be reserved"
run "Uni Net" me
[ "$rc" = 1 ] || fail "a network problem reads as a wrong password"
echo "wifi_login_test: ok"
