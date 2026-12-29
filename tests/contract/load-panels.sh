#!/bin/sh
# Load the panels that the desktop loads late or only when they are chosen, so that a
# mistake in one fails here: `load.sh shell-desktop` ends before they are read.
#
#   load-panels.sh [TREE]    default is shell-desktop/
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
tree=${1:-$here/../../shell-desktop}
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
rc=0
for panels in LaterPanels.qml waffle/WaffleFamily.qml; do
	[ -f "$tree/panelFamilies/$panels" ] || { echo "load-panels: $panels is missing"; exit 1; }
	rm -rf "$t/tree"
	cp -r "$tree" "$t/tree"
	name=$(basename "$panels" .qml)
	dir=$(dirname "panelFamilies/$panels")
	printf 'import "%s"\nimport QtQuick\nimport Quickshell\nShellRoot { %s {} }\n' "$dir" "$name" >"$t/tree/shell.qml"
	sh "$here/load.sh" "$t/tree" >"$t/out" 2>&1 || rc=1
	sed "s#$t/tree#$name#" "$t/out"
done
exit "$rc"
