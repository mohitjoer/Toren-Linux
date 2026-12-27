#!/bin/sh
echo "Take accounts out of the input and docker groups"

# Earlier versions put every administrator in both. A program of someone in
# `input` can read every key typed, passwords too, and one in `docker` can
# become root without a password. Nothing in Toren needs either. Docker keeps
# its group where its service is on.
set -eu

ROOT="${ROOT:-}"

[ ! -f "$ROOT/etc/toren-live" ] || exit 0

leave() {
	awk -F: -v g="$1" '$1 == g { gsub(",", "\n", $4); print $4 }' "$ROOT/etc/group" | while IFS= read -r who; do
		uid=$(awk -F: -v u="$who" '$1 == u { print $3; exit }' "$ROOT/etc/passwd")
		[ -n "$uid" ] && [ "$uid" -ge 1000 ] && [ "$uid" -lt 60000 ] || continue
		gpasswd ${ROOT:+-Q "$ROOT"} -d "$who" "$1" >/dev/null
		echo "  $who left the $1 group (to undo: sudo usermod -aG $1 $who)"
	done
}

leave input
[ -L "$ROOT/var/service/docker" ] || [ -L "$ROOT/etc/runit/runsvdir/default/docker" ] || leave docker
