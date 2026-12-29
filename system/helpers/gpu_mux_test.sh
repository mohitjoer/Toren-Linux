#!/bin/sh
# toren-gpu finds the ASUS GPU switch where 6.18 has it, and where 7.3 has it.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
want() {
	got=$(TOREN_SYSFS_ROOT="$T" python3 "$here/toren-gpu" mux get)
	case "$got" in
	*"$1"*) ;;
	*) echo "FAIL $2: $got"; exit 1 ;;
	esac
}
want '"capable": false' 'no switch'
new="$T/sys/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode"
mkdir -p "$new"
echo 1 >"$new/current_value"
want '"mode": "hybrid"' 'hybrid on 7.3'
want '"capable": true' 'found on 7.3'
echo 0 >"$new/current_value"
want '"mode": "discrete"' 'discrete on 7.3'
rm -r "$T/sys"
mkdir -p "$T/sys/devices/platform/asus-nb-wmi"
echo 0 >"$T/sys/devices/platform/asus-nb-wmi/gpu_mux_mode"
want '"mode": "discrete"' 'discrete on 6.18'
echo "gpu_mux_test: ok"
