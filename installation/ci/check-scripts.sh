#!/bin/sh
# Every tracked shell script must parse, each in the shell its first line names.
# (A bash script checked with sh fails on correct bash.)
set -eu
cd "$(dirname -- "$0")/../.."
n=0
bad=0
list=$(mktemp)
trap 'rm -f "$list"' EXIT
git ls-files >"$list"
while IFS= read -r f; do
	[ -f "$f" ] && [ ! -L "$f" ] || continue
	line=$(head -c 200 -- "$f" | tr -d '\0' | head -n 1)
	case $line in
	'#!'*bash*) shell=bash ;;
	'#!'*zsh* | '#!'*fish*) continue ;;
	'#!'*/sh | '#!'*/sh\ * | '#!'*env\ sh* | '#!'*dash*) shell=sh ;;
	*) case $f in *.sh) shell=sh ;; *) continue ;; esac ;;
	esac
	n=$((n + 1))
	if ! err=$($shell -n "$f" 2>&1); then
		echo "::error file=$f::$err"
		bad=$((bad + 1))
	fi
done <"$list"
echo "check-scripts: $n scripts checked, $bad broken"
[ "$n" -gt 100 ] || { echo "::error::only $n scripts were found; the check looks in the wrong place"; exit 1; }
[ "$bad" -eq 0 ]
