#!/bin/sh
# Load every panel of the desktop on a screen nobody sees, and fail on a mistake in one.
#
# load.sh has no display, so it ends at the first window and never reads the panels
# behind it. Here Weston gives one. The panels that load late or only when they are
# chosen are named on their own.
#
#   load-panels.sh [TREE]    default is shell-desktop/
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
tree=${1:-$here/../../shell-desktop}
for c in quickshell weston dbus-run-session; do
	command -v "$c" >/dev/null || { echo "load-panels: skip, no $c"; exit 0; }
done
t=$(mktemp -d)
weston=""
trap '[ -z "$weston" ] || kill "$weston" 2>/dev/null; rm -rf "$t"' EXIT
mkdir -m 700 "$t/run"
sh "$(dirname "$0")/stand-ins.sh" "$t/bin"
# exec: a kill must reach the program, or the desktop of the last round would go on,
# see the next tree being copied and write its errors into the next log.
clean() {
	exec env -i PATH="$t/bin:$PATH" LANG=C.UTF-8 HOME="$t" XDG_RUNTIME_DIR="$t/run" LIBGL_ALWAYS_SOFTWARE=1 GVFS_DISABLE_FUSE=1 "$@"
}
clean weston --backend=headless --renderer=pixman --width=1920 --height=1080 --socket=wl-panels >"$t/weston.log" 2>&1 &
weston=$!
i=0
while [ ! -S "$t/run/wl-panels" ] && [ "$i" -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
[ -S "$t/run/wl-panels" ] || { cat "$t/weston.log"; echo "load-panels: Weston did not start"; exit 1; }

rc=0
for panels in DesktopFamily.qml LaterPanels.qml waffle/WaffleFamily.qml; do
	name=$(basename "$panels" .qml)
	[ -f "$tree/panelFamilies/$panels" ] || { echo "load-panels: $panels is missing"; exit 1; }
	rm -rf "$t/tree"
	cp -r "$tree" "$t/tree"
	printf 'import "%s"\nimport QtQuick\nimport Quickshell\nShellRoot { %s {} }\n' "$(dirname "panelFamilies/$panels")" "$name" >"$t/tree/shell.qml"
	clean WAYLAND_DISPLAY=wl-panels QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software \
		timeout -k 2 20 dbus-run-session -- quickshell -p "$t/tree" >"$t/log" 2>&1 &
	run=$!
	# (JSON.parse: there is no Hyprland here to answer.) Loaded, or refused; then a moment for what the panels load themselves
	i=0
	while kill -0 "$run" 2>/dev/null && [ "$i" -lt 150 ] && ! grep -qE 'Configuration Loaded|Failed to load' "$t/log"; do sleep 0.1; i=$((i + 1)); done
	sleep 3
	kill "$run" 2>/dev/null || true
	wait "$run" 2>/dev/null || true
	bad=$(sed 's/\x1b\[[0-9;]*m//g' "$t/log" | grep -aE 'Failed to load configuration|caused by|is not installed|is not a type|unresolvable import|non-existent property|Cannot assign to|Syntax ?Error|Expected token|Type [A-Za-z_.]+ unavailable' | grep -av 'JSON.parse' | sort -u | head -12) || true
	if [ -n "$bad" ] || ! grep -q 'Configuration Loaded' "$t/log"; then
		echo "$bad"
		echo "load-panels: $name does not load"
		rc=1
	else
		echo "load-panels: ok, $name"
	fi
done
# Showing the desktop must not change the brightness
if grep -E '^brightnessctl .*(^| )(s|set) ' "$t/bin/asked"; then
	echo "load-panels: the brightness was set at start"
	rc=1
fi
exit "$rc"
