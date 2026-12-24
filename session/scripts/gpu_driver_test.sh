#!/bin/sh
# toren-gpu-driver against pretend cards and pretend package tools.
set -eu
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/root/proc/sys/kernel/random" "$T/root/usr/share/hwdata" "$T/root/usr/lib/modules/6.18.1_1" "$T/root/boot" "$T/home"
echo boot-1 >"$T/root/proc/sys/kernel/random/boot_id"
: >"$T/root/boot/vmlinuz-6.18.1_1"
printf '10de  NVIDIA Corporation\n\t25a2  GA107M [GeForce RTX 3050 Mobile]\n\t1c03  GP106 [GeForce GTX 1060 6GB]\n8086  Intel Corporation\n\t46a6  Alder Lake-P GT2 [Iris Xe Graphics]\n' >"$T/root/usr/share/hwdata/pci.ids"
stub() { printf '#!/bin/sh\n%s\n' "$2" >"$T/bin/$1"; chmod +x "$T/bin/$1"; }
# Installed packages are the files in $T/pkgs
mkdir -p "$T/pkgs"; : >"$T/pkgs/linux6.18"
stub xbps-query 'case "$1" in -l) for p in '"$T"'/pkgs/*; do echo "ii ${p##*/}-1_1 x"; done ;; -R) [ ! -e '"$T"'/noserver ] ;; *) [ -e '"$T"'/pkgs/"$1" ] ;; esac'
stub xbps-install 'echo "install $*" >>'"$T"'/calls; case "$1" in -S) [ ! -e '"$T"'/noserver ] ;; -y) [ ! -e '"$T"'/broken ] || exit 1; shift; for p; do : >'"$T"'/pkgs/$p; done ;; esac'
stub xbps-remove 'shift; echo "remove $*" >>'"$T"'/calls; for p; do rm -f '"$T"'/pkgs/$p; done'
stub xbps-reconfigure 'echo "reconfigure $*" >>'"$T"'/calls'
stub modinfo '[ ! -e '"$T"'/nobuild ]'
stub toren 'echo "toren $*" >>'"$T"'/calls'
stub notify-send 'echo "$*" >>'"$T"'/notes; cat '"$T"'/answer 2>/dev/null || true'
stub pkexec 'exec "$@"'
stub toren-shell 'echo "shell $*" >>'"$T"'/calls'
export PATH="$T/bin:$PATH" TOREN_GPU_ROOT="$T/root" TOREN_GPU_STATE="$T/state" XDG_STATE_HOME="$T/home"
card() { # slot vendor device driver
	d=$T/root/sys/bus/pci/devices/$1; mkdir -p "$d"
	echo 0x030000 >"$d/class"; echo "0x$2" >"$d/vendor"; echo "0x$3" >"$d/device"
	rm -f "$d/driver"; [ -z "$4" ] || ln -s "../../drivers/$4" "$d/driver"
}
reset() { rm -rf "$T/root/sys" "$T/state" "$T/home/toren" "$T/calls" "$T/notes" "$T/answer" "$T/nobuild" "$T/broken" "$T/noserver" "$T"/pkgs/nvidia*; : >"$T/calls"; : >"$T/notes"; }
run() { sh "$HERE/toren-gpu-driver" "$@"; }
want() { case "$2" in *"$3"*) ;; *) echo "gpu_driver_test: $1: wanted $3, got $2" >&2; exit 1 ;; esac; }
no() { case "$2" in *"$3"*) echo "gpu_driver_test: $1: did not want $3 in $2" >&2; exit 1 ;; esac; }

reset; want "no card" "$(run status)" '"state":"none"'
card 0 8086 46a6 i915; want intel "$(run status)" '"state":"builtin","card":"Intel Iris Xe Graphics"'
run notify; [ ! -s "$T/notes" ] || { echo "gpu_driver_test: Intel was offered a driver" >&2; exit 1; }
card 0 8086 46a6 ""; want "no driver" "$(run status)" '"state":"nodriver"'
card 0 8086 46a6 i915; card 1 10de 25a2 nouveau
want "two cards" "$(run status)" '"state":"offer","card":"NVIDIA GeForce RTX 3050 Mobile","id":"25a2","driver":"nouveau","package":"nvidia"'
for c in 1e02:nvidia 2182:nvidia 1df6:nvidia580 1c03:nvidia580 1340:nvidia580 12ba: 0fc6: 06c0:; do
	card 1 10de "${c%:*}" nouveau; want "$c" "$(run status)" "\"package\":\"${c#*:}\""
done
want "old card" "$(run status)" '"state":"old"'

# Ignored: offered once, and the offer stays in the status Settings reads
card 1 10de 25a2 nouveau; run notify; run notify
[ "$(grep -c 'Install your graphics driver' "$T/notes")" = 1 ] || { echo "gpu_driver_test: not offered exactly once" >&2; exit 1; }
want "still offered" "$(run status)" '"state":"offer"'
no "nothing done by itself" "$(cat "$T/calls")" install

# Accepted in the notification
rm -rf "$T/home/toren"; echo install >"$T/answer"; run notify
want "after install" "$(run status)" '"state":"restart"'
c=$(cat "$T/calls"); want order "$c" "toren snapshot create"
want headers "$c" "install -y linux6.18-headers nvidia nvidia-dkms"
want "restart notice" "$(cat "$T/notes")" "Restart to use the new graphics driver"
echo boot-2 >"$T/root/proc/sys/kernel/random/boot_id"; rm -f "$T/answer"
want "not loaded" "$(run status)" '"state":"notloaded"'
card 1 10de 25a2 nvidia; want active "$(run status)" '"state":"active"'
run notify; want "it works" "$(cat "$T/notes")" "The graphics driver works"
run remove >/dev/null; card 1 10de 25a2 nouveau; want removed "$(run status)" '"state":"offer"'

# Failures leave the basic driver, and say why
for f in noserver:reached broken:"could not be installed" nobuild:"could not be built"; do
	reset; card 1 10de 1c03 nouveau; : >"$T/${f%%:*}"
	if run install >/dev/null 2>&1; then echo "gpu_driver_test: $f passed" >&2; exit 1; fi
	want "$f" "$(run status)" '"state":"failed"'; want "$f" "$(run status)" "${f#*:}"
	[ -z "$(ls "$T/pkgs" | grep nvidia)" ] || { echo "gpu_driver_test: $f left the driver" >&2; exit 1; }
done
rm -f "$T/nobuild"; run install >/dev/null; want "second try" "$(run status)" '"state":"restart"'
# While it runs
mkdir -p "$T/state"; rm -f "$T"/pkgs/nvidia*; echo "Downloading" >"$T/state/step"
(flock 9; sleep 3) 9>"$T/state/lock" & sleep 0.5
want running "$(run status)" '"state":"installing"'; wait
echo "gpu_driver_test: ok"
