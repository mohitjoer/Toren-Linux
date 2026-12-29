#!/bin/sh
echo "The volume panel's Details button opens the volume control"

# The saved setting names a script that Toren does not have, so the button did nothing.
# One the person chose themselves is kept.
file="${XDG_CONFIG_HOME:-$HOME/.config}/toren/desktop/config.json"
[ -f "$file" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
jq -e '(.apps.volumeMixer? // "") | tostring | contains("launch_first_available.sh")' "$file" >/dev/null 2>&1 || exit 0
new="$file.toren-new"
if jq '.apps.volumeMixer = "pavucontrol"' "$file" >"$new" && [ -s "$new" ]; then
	mv -f "$new" "$file"
else
	rm -f "$new"
	exit 1
fi
