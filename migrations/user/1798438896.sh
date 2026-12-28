#!/bin/sh
echo "Count the OS age from the first install"

# It was the age of /, which a reinstall makes anew. The @home subvolume is kept.
awk '$4 == "/@home" && $5 == "/home" { own = 1 } END { exit !own }' "${TOREN_MOUNTINFO:-/proc/self/mountinfo}" || exit 0

file="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch/config.jsonc"
[ -f "$file" ] && command -v python3 >/dev/null 2>&1 || exit 0
python3 - "$file" <<'EOF'
import re, sys

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    old = f.read()

def age(row):
    if not re.search(r'"key"\s*:\s*"OS AGE"', row.group()):
        return row.group()
    return re.sub(r'("folders"\s*:\s*)"/"', r'\1"/home"', row.group())

# one object without another in it; braces inside its texts do not count
new = re.sub(r'\{(?:[^{}"]|"(?:[^"\\]|\\.)*")*\}', age, old)
if new != old:
    with open(path, "w", encoding="utf-8") as f:
        f.write(new)
EOF
