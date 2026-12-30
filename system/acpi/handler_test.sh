#!/bin/sh
# The power button shuts down only where no desktop can show its power menu, and
# nothing but elogind puts the computer to sleep.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir "$T/bin"
cat >"$T/bin/loginctl" <<'X'
#!/bin/sh
case "$1" in
list-sessions) printf '%s\n' "  c1 1000 toren seat0 tty1" ;;
show-session) cat "$T/session" ;;
esac
X
printf '#!/bin/sh\n' >"$T/bin/logger"
printf '#!/bin/sh\necho "$*" >"$T/off"\n' >"$T/bin/shutdown"
chmod +x "$T"/bin/*
export T
press() {
	printf 'Type=%s\nClass=%s\nActive=%s\n' "$1" "$2" "$3" >"$T/session"
	rm -f "$T/off"
	PATH="$T/bin:$PATH" sh "$here/handler.sh" power
	if [ -e "$T/off" ]; then echo off; else echo menu; fi
}
want() { [ "$1" = "$2" ] || { echo "FAIL $3: $1"; exit 1; }; }
want "$(press wayland user yes)" menu "the desktop"
want "$(press wayland greeter yes)" off "the login screen"
want "$(press tty user yes)" off "a text console"
want "$(press wayland user no)" off "a desktop that is not showing"
conf="$here/../elogind/90-toren-powerkey.conf"
grep -qx 'HandleLidSwitch=suspend' "$conf"
grep -qx 'HandleLidSwitchDocked=ignore' "$conf"
grep -qx 'HandlePowerKey=ignore' "$conf"
if grep -vE '^#' "$here/handler.sh" | grep -qE 'zzz|suspend'; then echo "FAIL: acpid must not put the computer to sleep"; exit 1; fi
grep -q -- '-c /usr/share/toren/acpi/events' "$here/../runit/sv-conf/acpid/conf"
echo "handler_test: ok"
