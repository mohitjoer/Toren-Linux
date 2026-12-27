#!/bin/sh
echo "Name the system Toren Linux 0.3.0 Beta"

# The installer wrote these files with the first beta's name, and no update
# touches them. Only that exact name is replaced; a changed greeting stays.
set -eu

ROOT="${ROOT:-}"

[ ! -f "$ROOT/etc/toren-live" ] || exit 0

FILE="$ROOT/usr/lib/os-release"
if grep -qx 'ID=toren' "$FILE" 2>/dev/null && grep -qx 'PRETTY_NAME="Toren Linux Beta 001"' "$FILE"; then
	sed -e 's/^PRETTY_NAME=.*/PRETTY_NAME="Toren Linux 0.3.0 Beta"/' \
		-e 's/^VERSION_ID=.*/VERSION_ID="0.3.0"/' \
		-e 's/^VERSION_CODENAME=.*/VERSION_CODENAME=beta/' "$FILE" >"$FILE.toren-new"
	chmod 0644 "$FILE.toren-new"
	mv -f "$FILE.toren-new" "$FILE"
fi

for f in issue issue.net motd; do
	[ -f "$ROOT/etc/$f" ] || continue
	grep -q 'Toren Linux Beta 001' "$ROOT/etc/$f" || continue
	sed -i 's/Toren Linux Beta 001/Toren Linux 0.3.0 Beta/' "$ROOT/etc/$f"
done
