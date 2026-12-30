#!/bin/sh
echo "Name the system Toren Linux 0.3.1 Beta"

# No update touches these files, which name the version that was installed. Only
# the exact earlier name is replaced; a changed greeting stays.
set -eu

ROOT="${ROOT:-}"

[ ! -f "$ROOT/etc/toren-live" ] || exit 0

FILE="$ROOT/usr/lib/os-release"
if grep -qx 'ID=toren' "$FILE" 2>/dev/null && grep -qx 'PRETTY_NAME="Toren Linux 0.3.0 Beta"' "$FILE"; then
	sed -e 's/^PRETTY_NAME=.*/PRETTY_NAME="Toren Linux 0.3.1 Beta"/' \
		-e 's/^VERSION_ID=.*/VERSION_ID="0.3.1"/' "$FILE" >"$FILE.toren-new"
	chmod 0644 "$FILE.toren-new"
	mv -f "$FILE.toren-new" "$FILE"
fi

for f in issue issue.net motd; do
	[ -f "$ROOT/etc/$f" ] || continue
	grep -qF 'Toren Linux 0.3.0 Beta' "$ROOT/etc/$f" || continue
	sed -i 's/Toren Linux 0\.3\.0 Beta/Toren Linux 0.3.1 Beta/' "$ROOT/etc/$f"
done
