#!/bin/sh
# Writes the qmldir files of the "waffle" panels, or checks them.
#
# Usage: waffle-qmldir.sh [--check]
#
# Quickshell reads every file that shell.qml can reach before it shows anything.
# The waffle panels are not in use on most systems and took 0.7 s of every start, so
# nothing imports them: shell.qml loads them by their path when they are chosen.
# Quickshell then has not made their modules, which these files do instead.
set -eu
# The same order on every machine
export LC_ALL=C
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"
bad=0
for dir in $(find modules/waffle -type d | sort); do
	list=$(for f in "$dir"/[A-Z]*.qml; do
		[ -f "$f" ] || continue
		name=$(basename "$f" .qml)
		if grep -q '^pragma Singleton' "$f"; then printf 'singleton '; fi
		echo "$name 1.0 $name.qml"
	done | sort)
	[ -n "$list" ] || continue
	want="module qs.$(echo "$dir" | tr / .)
$list"
	if [ "${1:-}" = --check ]; then
		[ "$want" = "$(cat "$dir/qmldir" 2>/dev/null)" ] || { echo "waffle-qmldir: $dir/qmldir is out of date; run shell-desktop/scripts/waffle-qmldir.sh" >&2; bad=1; }
	else
		printf '%s\n' "$want" >"$dir/qmldir"
	fi
done
if [ "${1:-}" = --check ]; then
	# What the start must not read
	if grep -nE '^import .*(waffle)' shell.qml panelFamilies/*.qml; then
		echo "waffle-qmldir: the panels above are read at every start; load them by their path" >&2
		bad=1
	fi
fi
exit "$bad"
