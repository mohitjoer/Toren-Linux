#!/bin/sh
echo "Point the system at torenlinux.dev"

# The installer wrote these files with an address the project does not own.
set -eu

ROOT="${ROOT:-}"

[ ! -f "$ROOT/etc/toren-live" ] || exit 0

FILE="$ROOT/usr/lib/os-release"
if grep -qx 'ID=toren' "$FILE" 2>/dev/null && grep -qx 'HOME_URL="https://github.com/mohitjoer/Toren-Linux"' "$FILE"; then
	sed 's#^HOME_URL=.*#HOME_URL="https://torenlinux.dev"#' "$FILE" >"$FILE.toren-new"
	chmod 0644 "$FILE.toren-new"
	mv -f "$FILE.toren-new" "$FILE"
fi

for f in issue issue.net motd; do
	[ -f "$ROOT/etc/$f" ] || continue
	grep -q 'https://torenos\.dev' "$ROOT/etc/$f" || continue
	sed -i 's#https://torenos\.dev#https://torenlinux.dev#' "$ROOT/etc/$f"
done
