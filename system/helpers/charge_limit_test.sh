#!/bin/sh
# The battery's charge limit, against a pretend /sys.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
bat=$t/sys/class/power_supply/BAT1
end=$bat/charge_control_end_threshold
mkdir -p "$bat" "$t/etc/toren"
export TOREN_CHARGE_ROOT="$t"
# check NAME START WANT [BATTERY]: the limit before and after
check() {
	name=$1 want=$3
	echo "$2" >"$end"
	touch -d @1 "$end"
	shift 3
	sh "$here/toren-charge-limit-apply" "$@"
	got=$(cat "$end")
	[ "$got" = "$want" ] || { echo "FAIL  $name: $got, expected $want"; exit 1; }
	echo "ok    $name"
}
untouched() { [ "$(stat -c %Y "$end")" = 1 ] || { echo "FAIL  it was written again"; exit 1; }; }
check 'the driver took the limit away after the start' 100 80
check 'the limit is there already' 80 80
untouched
check 'a laptop fix stays' 85 85
untouched
check 'udev leaves the default to its rules' 100 100 "$bat"
echo 60 >"$t/etc/toren/charge-limit"
check 'the choice of the person, after the start' 100 60
check 'the choice of the person, from udev' 80 60 "$bat"
echo 100 >"$t/etc/toren/charge-limit"
check 'the person wants a full battery' 100 100
untouched
echo rubbish >"$t/etc/toren/charge-limit"
check 'a broken file is no choice' 100 80
rm -r "$bat"
sh "$here/toren-charge-limit-apply" # a computer without a battery
echo 'charge limit: PASS'
