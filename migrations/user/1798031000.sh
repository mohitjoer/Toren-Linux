#!/bin/sh
echo "Use the Toren name in your own hooks, plugins and desktop choices"

# The variables Toren gives to hooks and plugins, and the name of the desktop,
# began with the project's former name.
cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
data="${XDG_DATA_HOME:-$HOME/.local/share}"

for dir in "$cfg/toren/hooks" "$data/toren/plugins"; do
	[ -d "$dir" ] || continue
	grep -rIl 'ASURA_[A-Z]' "$dir" 2>/dev/null | while IFS= read -r file; do
		[ -L "$file" ] || sed -i 's/\bASURA_\([A-Z]\)/TOREN_\1/g' "$file"
	done
done

# Your own default apps and screen sharing choices are read by desktop name.
for pair in asura-mimeapps.list:toren-mimeapps.list \
	xdg-desktop-portal/asura-portals.conf:xdg-desktop-portal/toren-portals.conf; do
	old=$cfg/${pair%%:*}
	new=$cfg/${pair##*:}
	if [ -f "$old" ] && [ ! -e "$new" ]; then
		cp -p "$old" "$new"
	fi
done
