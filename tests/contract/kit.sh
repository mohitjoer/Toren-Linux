#!/bin/sh
# Create every part of the plugin kit (qs.PluginKit) in both trees, the way a plugin
# does. Nothing in the desktop imports the kit, so load.sh passes with it broken; one
# singleton that does not resolve breaks every plugin. Same sandbox as load.sh.
command -v quickshell >/dev/null || { echo "kit: skip, no quickshell"; exit 0; }
root=$(cd "$(dirname "$0")/../.." && pwd)
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
sh "$(dirname "$0")/stand-ins.sh" "$t/bin"
fail=0
for tree in shell shell-desktop; do
	mkdir -p "$t/$tree" && mkdir -m 700 "$t/run-$tree"
	cp -r "$root/$tree/PluginKit" "$t/$tree/"
	{
		printf 'import QtQuick\nimport Quickshell\nimport qs.PluginKit\nimport qs.PluginKit.Singletons\nShellRoot {\n'
		printf '  Item { property color a: Theme.cream; property color b: Theme.cardTop; property int c: Motion.standard }\n'
		awk 'NF == 3 && $1 != "module" { print "  Item { " $1 " {} }" }' "$root/$tree/PluginKit/qmldir"
		printf '  Component.onCompleted: { console.log("kit ready", Theme.cream, Theme.cardTop); Qt.quit() }\n}\n'
	} >"$t/$tree/shell.qml"
	env -i PATH="$t/bin:$PATH" LANG=C.UTF-8 HOME="$t" XDG_RUNTIME_DIR="$t/run-$tree" XDG_CONFIG_HOME="$t/c" XDG_CACHE_HOME="$t/k" \
		XDG_STATE_HOME="$t/s" XDG_DATA_HOME="$t/d" QT_QPA_PLATFORM=offscreen \
		timeout -k 2 15 quickshell -p "$t/$tree/shell.qml" >"$t/log" 2>&1 || true
	bad=$(grep -E 'ERROR|WARN.*(Error|not a type|not installed|Unable to assign|non-existent)' "$t/log" | sort -u | head -20)
	if [ -n "$bad" ] || ! grep -q 'kit ready' "$t/log"; then
		echo "$bad"
		echo "kit: $tree/PluginKit does not load"
		fail=1
	else
		echo "kit: ok, $tree ($(grep -o 'kit ready.*' "$t/log"))"
	fi
done
exit $fail
