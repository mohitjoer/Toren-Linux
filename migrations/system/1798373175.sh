#!/bin/sh
echo "Put Hyprland's own \"not responding\" and permission dialogs back"

# Toren installed a script over hyprland-guiutils' hyprland-dialog. It could show
# a message but no buttons, so an app that hung could not be closed from it.
set -eu

ROOT="${ROOT:-}"
DIALOG="$ROOT/usr/bin/hyprland-dialog"

[ ! -f "$ROOT/etc/toren-live" ] || exit 0
grep -q 'hyprland-dialog fallback for Toren Linux' "$DIALOG" 2>/dev/null || exit 0

xbps-install -r "${ROOT:-/}" -Sfy hyprland-guiutils >/dev/null
if grep -q 'hyprland-dialog fallback for Toren Linux' "$DIALOG" 2>/dev/null; then
	echo "  the hyprland-guiutils package did not restore $DIALOG" >&2
	exit 1
fi
