#!/bin/sh
echo "Put the Toren Linux name back after a base-files update replaced it"

# base-files owns /usr/lib/os-release, so its update renamed installed systems
# to Void. system/xbps.d/toren.conf now preserves the file; this restores it.
set -eu

ROOT="${ROOT:-}"

[ ! -f "$ROOT/etc/toren-live" ] || exit 0
# Only a system Toren's installer made: it names GRUB's entries. A Void system
# that adopted Toren keeps its own name.
grep -q '^GRUB_DISTRIBUTOR="Toren Linux"' "$ROOT/etc/default/grub" 2>/dev/null || exit 0

FILE="$ROOT/usr/lib/os-release"
if grep -qx 'ID=toren' "$FILE" 2>/dev/null; then
	exit 0
fi

cat >"$FILE.toren-new" <<'EOF'
NAME="Toren Linux"
PRETTY_NAME="Toren Linux Beta 001"
ID=toren
ID_LIKE="void linux"
VERSION_ID="0.1"
VERSION_CODENAME=beta-001
HOME_URL="https://github.com/mohitjoer/Toren-Linux"
SUPPORT_URL="https://github.com/mohitjoer/Toren-Linux/issues"
BUG_REPORT_URL="https://github.com/mohitjoer/Toren-Linux/issues"
EOF
chmod 0644 "$FILE.toren-new"
mv -f "$FILE.toren-new" "$FILE"
