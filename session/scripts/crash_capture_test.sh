#!/bin/sh
# Which crashes the person hears about. Against a pretend /proc, with su and
# notify-send replaced, so it needs no root and shows nothing.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/proc" "$t/run/4242/hypr/real" "$t/run/4242/hypr/test"
# a user without a home, so the reports stay in here
cat >"$t/bin/id" <<'S'
#!/bin/sh
echo nobody-of-the-test
S
cat >"$t/bin/su" <<'S'
#!/bin/sh
shift 4
exec sh -c "$@"
S
cat >"$t/bin/notify-send" <<S
#!/bin/sh
echo "\$*" >>"$t/shown"
S
chmod +x "$t/bin"/*
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$t/run/4242/bus"

# proc PID NAME DUMPING NSPID CMDLINE [ENV...]
proc() {
	d=$t/proc/$1
	mkdir -p "$d/task/$1" "$d/root"
	printf '%s\n' "$2" >"$d/comm"
	printf 'Uid:\t4242\t4242\t4242\t4242\nNSpid:\t%s\nCoreDumping:\t%s\n' "$4" "$3" >"$d/status"
	printf '%s' "$5" | tr ' ' '\0' >"$d/cmdline"
	shift 5
	: >"$d/environ"
	for e in "$@"; do printf '%s\0' "$e" >>"$d/environ"; done
}
proc 10 Hyprland 0 10 Hyprland
proc 11 Hyprland 0 11 'Hyprland -c test' WAYLAND_DISPLAY=wayland-1
printf '10\nwayland-1\n' >"$t/run/4242/hypr/real/hyprland.lock"
printf '11\nwayland-2\n' >"$t/run/4242/hypr/test/hyprland.lock"
mine='WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE=real'

n=0
# crash PID SIGNAL THREAD: prints what was shown and why it was quiet
crash() {
	n=$((n + 1))
	: >"$t/shown"
	env PATH="$t/bin:$PATH" TOREN_CRASH_PROC="$t/proc" TOREN_CRASH_RUN="$t/run" TOREN_CRASH_WAIT=0 \
		sh "$here/toren-crash-capture" "$1" 4242 4242 "$2" "$n" "$3" </dev/null
	# it finishes in the background
	i=0
	while [ $i -lt 60 ]; do
		f=$(ls "$t"/run/4242/toren-crashes/*-"$n".*.txt)
		if [ -s "$t/shown" ] || grep -q '^Quiet:' "$f"; then break; fi
		sleep 0.05
		i=$((i + 1))
	done
	got="$(cut -d' ' -f7- "$t/shown")$(sed -n 's/^Quiet: /quiet: /p' "$f")"
}
# An app is shown the third time in a day: crash it twice before.
third() {
	crash "$@"
	expect 'quiet: saved only' "$3, the first time"
	crash "$@"
	expect 'quiet: saved only' "$3, the second time"
	crash "$@"
}
expect() {
	case "$got" in "$1"*) echo "ok    $2" ;; *)
		echo "FAIL  $2: expected \"$1\", got \"$got\""
		cat "$f"
		exit 1
		;;
	esac
}

# shellcheck disable=SC2086
proc 20 editor 1 20 '/usr/bin/editor file' $mine
third 20 11 worker
expect 'editor crashed (signal 11)' 'the third crash in a day is shown, by the name of the program'
grep -q '^Cmdline: /usr/bin/editor file' "$f"
crash 20 11 worker
expect 'quiet: it was shown today already' 'once a day'
crash 20 6 worker
expect 'editor crashed (signal 6)' 'another kind of crash is news'

# shellcheck disable=SC2086
proc 21 player 1 '21 2' 'player' $mine
crash 21 11 player
expect 'quiet: it ran in a sandbox' 'a sandbox is quiet'
: >"$t/proc/21/root/.flatpak-info"
third 21 11 player
expect 'player crashed' 'a Flatpak app is an app of the person'

proc 22 runit 0 22 'runit'
crash 22 5 chromium
expect 'quiet: it ran in a sandbox' 'a number from inside a sandbox'
! grep -q runit "$f" || { echo 'FAIL  another program is blamed'; exit 1; }

# shellcheck disable=SC2086
proc 23 chromium 1 23 'chromium --headless --dump-dom x' $mine
crash 23 5 chromium
expect 'quiet: it ran without a window' 'a browser without a window'

# shellcheck disable=SC2086
proc 31 chromium 1 31 'chromium --type=gpu-process --x' $mine
crash 31 5 chromium
expect 'quiet: its program starts this part again' 'the graphics part of a browser'
# shellcheck disable=SC2086
proc 32 chromium 1 32 'chromium --x' $mine
third 32 5 chromium
expect 'chromium crashed' 'a whole browser'

# shellcheck disable=SC2086
proc 24 orca-ide 1 24 '/tmp/.mount_orca-abc/orca-ide --type=utility' $mine
crash 24 7 Chrome_ChildIOT
expect 'quiet: its AppImage was closing' 'an AppImage that quits'

# shellcheck disable=SC2086
proc 25 ghostty 1 25 'ghostty -e btop' $mine
crash 25 11 ghostty
expect 'quiet: its window was closing' 'a terminal that closes'
echo '99 ' >"$t/proc/25/task/25/children"
third 25 11 renderer
expect 'ghostty crashed' 'a terminal in use'

proc 26 quickshell 1 26 'quickshell' WAYLAND_DISPLAY=wayland-2 HYPRLAND_INSTANCE_SIGNATURE=test
crash 26 6 quickshell
expect 'quiet: it was on a test desktop' 'on a test desktop'
proc 27 hypridle 1 27 'hypridle' WAYLAND_DISPLAY=wayland-9
crash 27 6 hypridle
expect 'quiet: the desktop it was on had closed' 'after the session ended'

proc 28 Hyprland 1 28 'Hyprland -c test' WAYLAND_DISPLAY=wayland-1
crash 28 6 Hyprland
expect 'quiet: it was a test desktop' 'a test desktop'
proc 30 Hyprland 1 30 'Hyprland --config /tmp/x.conf'
touch -d @0 "$t/run/4242/hypr/real/hyprland.lock"
crash 30 6 Hyprland
expect 'quiet: it was a test desktop, and yours' 'a test desktop without a screen'
# started again after the crash: the lock is newer than it
touch "$t/run/4242/hypr/real/hyprland.lock"
crash 30 6 Hyprland
expect 'Hyprland crashed' 'the desktop crashed and was started again'
rm -f "$t"/run/4242/toren-crashes/.shown-Hyprland-*
rm "$t/run/4242/hypr/real/hyprland.lock"
proc 29 Hyprland 1 29 'Hyprland'
crash 29 6 Hyprland
expect 'Hyprland crashed' 'the desktop itself is always news'
echo 'crash capture: PASS'
