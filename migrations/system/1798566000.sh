#!/bin/sh
echo "Let every user read the package repository settings again"

# Two older migrations wrote these files anew and left them readable by root
# only, so a search for packages without sudo did not see Toren's repositories.
ROOT="${ROOT:-}"

for f in "$ROOT"/etc/xbps.d/*.conf "$ROOT"/usr/share/xbps.d/*.conf; do
	[ -f "$f" ] && [ ! -L "$f" ] || continue
	[ -z "$(find "$f" -prune ! -perm -0444)" ] || chmod 0644 "$f"
done
exit 0
