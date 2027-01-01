#!/bin/sh
# End-to-end installer test: install Toren from a built ISO onto a disk image,
# then check the result.
#
# Usage: installation/ci/installer-e2e.sh ISO MODE OUTDIR
#   MODE plain  Btrfs, no encryption. The installed disk is then booted in
#               QEMU (BIOS), and the test passes when runit reaches stage 2.
#               Then a snapshot of it is started from the boot menu, which must
#               give a system that can be written to.
#               Last, the installed system is broken on purpose, and has to start
#               that snapshot by itself.
#   MODE uefi   plain, on UEFI firmware: an EFI partition, GRUB for UEFI, and a
#               boot through OVMF that has no saved boot entry, like a disk moved
#               to another laptop.
#   MODE luks   Btrfs on LUKS2. The installed disk is unlocked with the
#               passphrase, its crypttab, fstab and GRUB command line are
#               checked, then it is booted in QEMU and unlocked over serial.
#   MODE copy   plain without the ready-made image, which is the fallback.
#   MODE reinstall, reinstall-luks
#               plain or luks, then "Reinstall Toren, keep my files" over it:
#               the files must be the same and the system new, and then the
#               checks and the boot of plain or luks follow.
#
# The installer that runs is this checkout's installation/toren-installer.sh,
# inside the ISO's own live rootfs (read-only, with a tmpfs overlay on top),
# so it copies exactly the system the ISO would install. The host's
# /sys/firmware/efi is hidden, so nothing can write the host's NVRAM: that makes
# it a BIOS install, and `uefi` puts an empty directory there instead.
#
# Needs root (sudo), loop devices, qemu-system-x86_64 (plain mode) and,
# ideally, /dev/kvm. Writes OUTDIR/install.log, OUTDIR/serial.log (plain).
set -eu

ISO=${1:?usage: installer-e2e.sh ISO MODE OUTDIR}
MODE=${2:?usage: installer-e2e.sh ISO MODE OUTDIR}
OUT=${3:?usage: installer-e2e.sh ISO MODE OUTDIR}
AGAIN=0
UEFI=0
case "$MODE" in
uefi) MODE=plain; UEFI=1 ;;
plain|luks|copy) ;;
reinstall) MODE=plain; AGAIN=1 ;;
reinstall-luks) MODE=luks; AGAIN=1 ;;
*) echo "installer-e2e: MODE must be plain, uefi, luks, copy, reinstall or reinstall-luks" >&2; exit 2 ;;
esac

REPO_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
mkdir -p "$OUT"
OUT=$(CDPATH='' cd -- "$OUT" && pwd)
WORK=$(mktemp -d)
ISO_MNT="$WORK/iso"
SQUASH_MNT="$WORK/squash"
ROOTFS_MNT="$WORK/rootfs"
OVL="$WORK/overlay"
CHROOT="$WORK/chroot"
DISK="$WORK/disk.img"
TARGET_MNT="$WORK/target"
LOOP=""
SERIAL_HELPER_PID=""
PASSPHRASE="toren-ci-passphrase"
USER_NAME="ciuser"
USER_PASS="ci-password-123"

log() { printf 'installer-e2e: %s\n' "$*"; }

cleanup() {
	set +e
	for m in "$TARGET_MNT/dev" "$TARGET_MNT/proc" "$TARGET_MNT/sys" "$TARGET_MNT/.snapshots" \
		"$TARGET_MNT/boot" "$TARGET_MNT" \
		"$CHROOT/sys/firmware" "$CHROOT/run/initramfs/live" "$CHROOT/run" "$CHROOT/sys" "$CHROOT/proc" \
		"$CHROOT/dev/pts" "$CHROOT/dev" "$CHROOT" "$OVL" \
		"$ROOTFS_MNT" "$SQUASH_MNT" "$ISO_MNT"; do
		mountpoint -q "$m" 2>/dev/null && sudo umount -l "$m"
	done
	[ -e /dev/mapper/toren_ci ] && sudo cryptsetup close toren_ci
	[ -e /dev/mapper/toren_root ] && sudo cryptsetup close toren_root
	[ -n "$LOOP" ] && sudo losetup -d "$LOOP"
	[ -f "$WORK/qemu.pid" ] && sudo kill "$(sudo cat "$WORK/qemu.pid")" 2>/dev/null
	[ -n "$SERIAL_HELPER_PID" ] && kill "$SERIAL_HELPER_PID" 2>/dev/null
	sudo rm -rf "$WORK"
}
trap cleanup EXIT

# ── 1. The ISO's live root, writable through an overlay ──────────────────────
mkdir -p "$ISO_MNT" "$SQUASH_MNT" "$ROOTFS_MNT" "$OVL" "$CHROOT" "$TARGET_MNT"
sudo mount -o loop,ro "$ISO" "$ISO_MNT"
sudo mount -o loop,ro "$ISO_MNT/LiveOS/squashfs.img" "$SQUASH_MNT"
LOWER="$SQUASH_MNT"
if [ -f "$SQUASH_MNT/LiveOS/rootfs.img" ]; then
	sudo mount -o loop,ro "$SQUASH_MNT/LiveOS/rootfs.img" "$ROOTFS_MNT"
	LOWER="$ROOTFS_MNT"
fi
sudo mount -t tmpfs -o size=4G tmpfs "$OVL"
sudo mkdir -p "$OVL/upper" "$OVL/work"
sudo mount -t overlay overlay -o "lowerdir=$LOWER,upperdir=$OVL/upper,workdir=$OVL/work" "$CHROOT"

sudo mount --bind /dev "$CHROOT/dev"
sudo mount --bind /dev/pts "$CHROOT/dev/pts"
sudo mount -t proc proc "$CHROOT/proc"
sudo mount --bind /sys "$CHROOT/sys"
# BIOS or UEFI: the installer decides by /sys/firmware/efi.
sudo mount -t tmpfs tmpfs "$CHROOT/sys/firmware"
[ "$UEFI" = 0 ] || sudo mkdir "$CHROOT/sys/firmware/efi"
sudo mount -t tmpfs tmpfs "$CHROOT/run"
# The install medium, where the live system has it, so its image is checked too.
sudo mkdir -p "$CHROOT/run/initramfs/live"
sudo mount --bind "$ISO_MNT" "$CHROOT/run/initramfs/live"

# This checkout's installer, not the one baked into the ISO.
sudo install -m 0755 "$REPO_ROOT/installation/toren-installer.sh" "$CHROOT/tmp/toren-installer.sh"
printf '%s\n' "$PASSPHRASE" | sudo tee "$CHROOT/tmp/luks-passphrase" >/dev/null

# ── 2. The target disk ──────────────────────────────────────────────────────
# A reinstall needs room for two systems; the file only takes what is written.
if [ "$AGAIN" = 1 ]; then truncate -s 24G "$DISK"; else truncate -s 12G "$DISK"; fi
df -h "$WORK"
LOOP=$(sudo losetup -fP --show "$DISK")
log "target disk $LOOP ($MODE)"

if [ "$MODE" = luks ]; then
	ENC_FLAG=--encrypt
	ENC_ENV="TOREN_LUKS_PASSPHRASE_FILE=/tmp/luks-passphrase"
else
	ENC_FLAG=--no-encrypt
	ENC_ENV=""
fi
[ "$MODE" != copy ] || ENC_ENV="TOREN_INSTALL_COPY=1"

# The answers, in the order the installer asks: filesystem (1 = Btrfs),
# hostname, user, password twice, lock root (Y), the kernel (1 = standard), the YES that erases the disk,
# no reboot, and the final Enter.
log "running the installer"
set +e
# The log is written by this (unprivileged) shell on purpose: it lands in OUTDIR.
# shellcheck disable=SC2024,SC2086
printf '1\ntoren-ci\n%s\n%s\n%s\nY\n1\nYES\nn\n\n' "$USER_NAME" "$USER_PASS" "$USER_PASS" |
	sudo chroot "$CHROOT" /usr/bin/env -i PATH=/usr/bin:/usr/sbin:/bin:/sbin TERM=dumb HOME=/root $ENC_ENV \
		sh /tmp/toren-installer.sh "$ENC_FLAG" "$LOOP" >"$OUT/install.log" 2>&1
rc=$?
set -e
tail -n 40 "$OUT/install.log"
if [ "$rc" -ne 0 ]; then
	echo "::error::the installer exited $rc (full log in install.log)"
	exit 1
fi
grep -E "took|Reading and checking|\[[0-9.]+/5\]" "$OUT/install.log"
[ "$(sudo cat "$CHROOT/run/toren-live-preload/result" 2>/dev/null)" = good ] || {
	echo "::error::the installer did not check the install medium"
	exit 1
}
if [ "$MODE" = copy ]; then
	want="Deploying rootfs via sequential stream"
else
	want="Writing the system image to"
fi
if ! grep -q "$want" "$OUT/install.log" || grep -q "could not be written" "$OUT/install.log"; then
	echo "::error::the system did not get on the disk the way $MODE should ($want)"
	exit 1
fi
grep -q "All post-installation verification checks passed" "$OUT/install.log" || {
	echo "::error::the installer finished without passing its own verification"
	exit 1
}
log "installer finished and verified itself"
# The partition that holds the system: UEFI has its EFI partition first.
if [ "$UEFI" = 1 ]; then SYS=p2; else SYS=p1; fi

# The installer unmounts what it mounted; close its LUKS mapping too if it is
# still open, then re-attach the image so the partitions are read afresh.
[ -e /dev/mapper/toren_root ] && sudo cryptsetup close toren_root
sudo losetup -d "$LOOP"
LOOP=$(sudo losetup -fP --show "$DISK")
sudo udevadm settle 2>/dev/null || true
sleep 1

if [ "$AGAIN" = 1 ]; then
	# ── 2b. Reinstall over it, and keep the files ───────────────────────────
	if [ "$MODE" = luks ]; then OLD_PART="${LOOP}p2"; else OLD_PART="${LOOP}p1"; fi
	open_top() {
		dev=$OLD_PART
		if [ "$MODE" = luks ]; then
			printf '%s' "$PASSPHRASE" | sudo cryptsetup open --key-file=- "$OLD_PART" toren_ci
			dev=/dev/mapper/toren_ci
		fi
		sudo mount -o subvolid=5 "$dev" "$TARGET_MNT"
	}
	close_top() {
		sudo umount "$TARGET_MNT"
		[ "$MODE" != luks ] || sudo cryptsetup close toren_ci
	}
	# Name, owner, mode, time and contents of every file at home
	home_sum() {
		sudo sh -c 'cd "$1" && find . -printf "%p %U %G %m %T@ %l\n" | sort && find . -type f -print0 | sort -z | xargs -0r sha256sum' sh "$TARGET_MNT/@home"
	}
	open_top
	sudo mkdir -p "$TARGET_MNT/@home/$USER_NAME/My Photos"
	sudo dd if=/dev/urandom of="$TARGET_MNT/@home/$USER_NAME/My Photos/a picture.jpg" bs=1M count=8 status=none
	sudo touch "$TARGET_MNT/@/usr/toren-ci-old-system"
	home_sum >"$WORK/home.before"
	OLD_HASH=$(sudo grep "^$USER_NAME:" "$TARGET_MNT/@/etc/shadow" | cut -d: -f2)
	close_top
	{
		echo "mode: reinstall"
		echo "disk: $LOOP"
		echo "toren_partition: $OLD_PART"
		[ "$MODE" != luks ] || echo "luks_password: $PASSPHRASE"
	} | sudo tee "$CHROOT/tmp/again" >/dev/null
	log "reinstalling, keeping the files"
	# shellcheck disable=SC2024
	sudo chroot "$CHROOT" /usr/bin/env -i PATH=/usr/bin:/usr/sbin:/bin:/sbin TERM=dumb HOME=/root \
		sh /tmp/toren-installer.sh --config /tmp/again </dev/null >"$OUT/reinstall.log" 2>&1 || {
		tail -n 40 "$OUT/reinstall.log"
		echo "::error::the reinstall failed (full log in reinstall.log)"
		exit 1
	}
	tail -n 20 "$OUT/reinstall.log"
	open_top
	home_sum >"$WORK/home.after"
	diff "$WORK/home.before" "$WORK/home.after" || { echo "::error::the reinstall changed something in /home"; exit 1; }
	sudo test ! -e "$TARGET_MNT/@/usr/toren-ci-old-system" || { echo "::error::the old system is still in place"; exit 1; }
	sudo sh -c 'ls -d "$1"/@before-reinstall-*' sh "$TARGET_MNT" || { echo "::error::the old system was not kept"; exit 1; }
	[ "$(sudo grep "^$USER_NAME:" "$TARGET_MNT/@/etc/shadow" | cut -d: -f2)" = "$OLD_HASH" ] || { echo "::error::the password is not the same"; exit 1; }
	[ "$(sudo cat "$TARGET_MNT/@/etc/hostname")" = toren-ci ] || { echo "::error::the computer's name is not the same"; exit 1; }
	close_top
	log "the reinstall kept the files, the account and the name"
fi

if [ "$MODE" = luks ]; then
	# ── 3a. Encrypted: unlock with the passphrase and check the wiring ──────
	ROOT_PART="${LOOP}p2"
	sudo cryptsetup isLuks "$ROOT_PART" || { echo "::error::$ROOT_PART is not LUKS"; exit 1; }
	printf '%s' "$PASSPHRASE" | sudo cryptsetup open --key-file=- "$ROOT_PART" toren_ci
	LUKS_UUID=$(sudo cryptsetup luksUUID "$ROOT_PART")
	sudo mount -o subvol=@ /dev/mapper/toren_ci "$TARGET_MNT"
	sudo mount "${LOOP}p1" "$TARGET_MNT/boot"
	sudo grep -q "UUID=$LUKS_UUID" "$TARGET_MNT/etc/crypttab" || { echo "::error::crypttab does not name the LUKS partition"; exit 1; }
	sudo grep -q "rd.luks.uuid=$LUKS_UUID" "$TARGET_MNT/etc/default/grub" || { echo "::error::GRUB_CMDLINE_LINUX lacks rd.luks.uuid"; exit 1; }
	sudo grep -q "rd.luks.uuid=$LUKS_UUID" "$TARGET_MNT/boot/grub/grub.cfg" || { echo "::error::grub.cfg lacks rd.luks.uuid"; exit 1; }
	sudo grep -qE '^UUID=[^ ]+ +/ +btrfs' "$TARGET_MNT/etc/fstab" || { echo "::error::fstab has no Btrfs root"; exit 1; }
	sudo grep -qE ' /boot +ext4' "$TARGET_MNT/etc/fstab" || { echo "::error::fstab has no /boot"; exit 1; }
	log "LUKS install: crypttab, fstab and GRUB agree ($LUKS_UUID)"
	GRUB_CFG="$TARGET_MNT/boot/grub/grub.cfg"
	# Verify greetd session & Plymouth handling on the installed rootfs
	for f in \
		usr/share/toren/session/toren-greeter \
		usr/share/toren/session/toren-session; do
		sudo test -x "$TARGET_MNT/$f" || { echo "::error::missing executable $f" >&2; exit 1; }
	done
	for f in \
		usr/share/toren/greeter/shell.qml \
		usr/share/toren/session/greetd/config.toml; do
		[ -f "$TARGET_MNT/$f" ] || { echo "::error::missing $f" >&2; exit 1; }
	done
	grep -q '^command = "/usr/share/toren/session/toren-greeter"$' "$TARGET_MNT/etc/greetd/config.toml" || { echo "::error::greetd does not run toren-greeter" >&2; exit 1; }
	sudo grep -q '/usr/bin/pkill -9 -x plymouthd' "$TARGET_MNT/etc/sudoers.d/zz-toren-greeter" || { echo "::error::greeter sudoers lacks plymouth pkill fallback" >&2; exit 1; }
	[ -L "$TARGET_MNT/etc/runit/runsvdir/default/greetd" ] || { echo "::error::missing greetd service link" >&2; exit 1; }
	[ -f "$TARGET_MNT/etc/greetd/config.toml" ] || { echo "::error::missing greetd config.toml" >&2; exit 1; }
	# /etc/sudoers.d is 0750 root:root, so an unprivileged test cannot even
	# stat inside it; ask root, which is who sudo consults.
	sudo test -f "$TARGET_MNT/etc/sudoers.d/zz-toren-greeter" || { echo "::error::missing greeter sudoers drop-in" >&2; exit 1; }
	grep -q 'plymouth' "$TARGET_MNT/etc/rc.shutdown" || { echo "::error::missing plymouth splash in rc.shutdown" >&2; exit 1; }
	grep -q '^\[initial_session\]' "$TARGET_MNT/etc/greetd/config.toml" || { echo "::error::missing greetd initial_session for luks install" >&2; exit 1; }
	grep -q '^command = "/usr/share/toren/session/toren-session"' "$TARGET_MNT/etc/greetd/config.toml" || { echo "::error::missing toren-session initial command" >&2; exit 1; }
	grep -q "^user = \"$USER_NAME\"" "$TARGET_MNT/etc/greetd/config.toml" || { echo "::error::greetd initial_session does not name $USER_NAME" >&2; exit 1; }

sudo sed -i -E '/^\s*linux\s/{s/ (quiet|splash|loglevel=[0-9]+|rd\.plymouth=1|plymouth\.enable=1|plymouth\.ignore-serial-consoles|console=tty0|console=ttyS0[^ ]*)//g; s/$/ console=ttyS0,115200/}' "$GRUB_CFG"
	sudo umount "$TARGET_MNT/boot"
	sudo umount "$TARGET_MNT"
	sudo cryptsetup close toren_ci
	sudo losetup -d "$LOOP"
	LOOP=""
else

# ── 3b. Plain: boot the installed disk ──────────────────────────────────────
# The installed command line is quiet and ends on console=tty0. For the test,
# make the serial port the console and drop the quiet, in the test's copy only.
ROOT_PART="$LOOP$SYS"
if [ "$UEFI" = 1 ]; then
	[ "$(sudo blkid -s TYPE -o value "${LOOP}p1")" = vfat ] || { echo "::error::the first partition is not an EFI partition"; exit 1; }
	sudo mount -o ro "${LOOP}p1" "$TARGET_MNT"
	for f in EFI/BOOT/BOOTX64.EFI EFI/Toren/grubx64.efi; do
		sudo test -s "$TARGET_MNT/$f" || { echo "::error::$f is not on the EFI partition"; exit 1; }
	done
	sudo umount "$TARGET_MNT"
	log "UEFI install: the EFI partition has GRUB, also as the default"
fi
sudo mount -o subvol=@ "$ROOT_PART" "$TARGET_MNT"
sudo cat "$TARGET_MNT/etc/fstab" >"$WORK/fstab"
GRUB_CFG="$TARGET_MNT/boot/grub/grub.cfg"
sudo test -s "$GRUB_CFG" || { echo "::error::no grub.cfg on the installed disk"; exit 1; }
# Verify greetd session & Plymouth handling on the installed rootfs
for f in \
	usr/share/toren/session/toren-greeter \
	usr/share/toren/session/toren-session; do
	sudo test -x "$TARGET_MNT/$f" || { echo "::error::missing executable $f" >&2; exit 1; }
done
for f in \
	usr/share/toren/greeter/shell.qml \
	usr/share/toren/session/greetd/config.toml; do
	[ -f "$TARGET_MNT/$f" ] || { echo "::error::missing $f" >&2; exit 1; }
done
grep -q '^command = "/usr/share/toren/session/toren-greeter"$' "$TARGET_MNT/etc/greetd/config.toml" || { echo "::error::greetd does not run toren-greeter" >&2; exit 1; }
sudo grep -q '/usr/bin/pkill -9 -x plymouthd' "$TARGET_MNT/etc/sudoers.d/zz-toren-greeter" || { echo "::error::greeter sudoers lacks plymouth pkill fallback" >&2; exit 1; }
[ -L "$TARGET_MNT/etc/runit/runsvdir/default/greetd" ] || { echo "::error::missing greetd service link" >&2; exit 1; }
[ -f "$TARGET_MNT/etc/greetd/config.toml" ] || { echo "::error::missing greetd config.toml" >&2; exit 1; }
# /etc/sudoers.d is 0750 root:root; stat as root, as sudo would.
sudo test -f "$TARGET_MNT/etc/sudoers.d/zz-toren-greeter" || { echo "::error::missing greeter sudoers drop-in" >&2; exit 1; }
grep -q 'plymouth' "$TARGET_MNT/etc/rc.shutdown" || { echo "::error::missing plymouth splash in rc.shutdown" >&2; exit 1; }
! grep -q '^\[initial_session\]' "$TARGET_MNT/etc/greetd/config.toml" || { echo "::error::unexpected greetd initial_session on plain install" >&2; exit 1; }

# A snapshot for the second boot. Its own service reports over serial what the
# root is and whether it takes a write.
SNAP=manual-20260101-000000
sudo mount -o subvol=@snapshots "$ROOT_PART" "$TARGET_MNT/.snapshots"
sudo btrfs subvolume snapshot "$TARGET_MNT" "$TARGET_MNT/.snapshots/$SNAP" >/dev/null
sudo mkdir -p "$TARGET_MNT/.snapshots/$SNAP/etc/sv/toren-ci-root"
sudo tee "$TARGET_MNT/.snapshots/$SNAP/etc/sv/toren-ci-root/run" >/dev/null <<'RUN'
#!/bin/sh
if touch /usr/toren-ci-write 2>/dev/null; then can=writable; else can=read-only; fi
# More than once: a kernel message can land in the middle of a line.
for _ in 1 2 3 4 5; do
	echo "TOREN-CI snapshot root: $(findmnt -no FSTYPE /) $can" >/dev/ttyS0
	sleep 3
done
exec sleep infinity
RUN
sudo chmod 0755 "$TARGET_MNT/.snapshots/$SNAP/etc/sv/toren-ci-root/run"
sudo ln -s /etc/sv/toren-ci-root "$TARGET_MNT/.snapshots/$SNAP/etc/runit/runsvdir/default/toren-ci-root"
sudo btrfs property set -ts "$TARGET_MNT/.snapshots/$SNAP" ro true
# An older one whose name sorts after it: the rescue must go by the date.
sudo btrfs subvolume snapshot -r "$TARGET_MNT" "$TARGET_MNT/.snapshots/pre-update-20250101-000000" >/dev/null
for m in dev proc sys; do sudo mount --bind "/$m" "$TARGET_MNT/$m"; done
sudo chroot "$TARGET_MNT" grub-mkconfig -o /boot/grub/grub.cfg >"$OUT/grub-mkconfig.log" 2>&1 || {
	cat "$OUT/grub-mkconfig.log"
	echo "::error::grub-mkconfig failed with a snapshot present"
	exit 1
}
for m in dev proc sys; do sudo umount "$TARGET_MNT/$m"; done
sudo umount "$TARGET_MNT/.snapshots"
sudo grep -qF "menuentry \"Toren Linux (snapshot $SNAP)\"" "$GRUB_CFG" || {
	cat "$OUT/grub-mkconfig.log"
	echo "::error::the snapshot is not in the boot menu"
	exit 1
}

sudo sed -i -E '/^\s*linux\s/{s/ (quiet|splash|loglevel=[0-9]+|rd\.plymouth=1|plymouth\.enable=1|plymouth\.ignore-serial-consoles|console=tty0|console=ttyS0[^ ]*)//g; s/$/ console=ttyS0,115200/}' "$GRUB_CFG"
sudo umount "$TARGET_MNT"
sudo losetup -d "$LOOP"
LOOP=""
fi

ACCEL="-cpu qemu64"
[ -w /dev/kvm ] && ACCEL="-enable-kvm -cpu host"
if [ "$UEFI" = 1 ]; then
	sudo grep -qE ' /boot/efi +vfat' "$WORK/fstab" || { echo "::error::fstab has no /boot/efi"; exit 1; }
	for d in /usr/share/OVMF /usr/share/edk2/x64; do
		for v in _4M .4m ""; do
			[ -f "$d/OVMF_CODE$v.fd" ] && [ -f "$d/OVMF_VARS$v.fd" ] || continue
			cp "$d/OVMF_VARS$v.fd" "$WORK/vars.fd"
			ACCEL="$ACCEL -machine q35 -drive if=pflash,format=raw,readonly=on,file=$d/OVMF_CODE$v.fd -drive if=pflash,format=raw,file=$WORK/vars.fd"
			break 2
		done
	done
	[ -f "$WORK/vars.fd" ] || { echo "::error::no OVMF firmware; install ovmf"; exit 1; }
fi
SERIAL_SOCKET="$WORK/serial.sock"
if [ "$MODE" = luks ]; then
	sudo python3 - "$SERIAL_SOCKET" "$OUT/serial.log" "$PASSPHRASE" <<'PY' &
import re
import socket
import sys
import time

sock_path, log_path, passphrase = sys.argv[1:]
deadline = time.time() + 90
while time.time() < deadline:
    try:
        stream = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        stream.connect(sock_path)
        break
    except OSError:
        time.sleep(0.1)
else:
    raise SystemExit("serial helper: QEMU socket did not open")

prompt = re.compile(rb"passphrase|password|unlock", re.I)
sent = False
buf = b""
with open(log_path, "ab", buffering=0) as log:
    while True:
        data = stream.recv(4096)
        if not data:
            break
        log.write(data)
        if not sent:
            buf = (buf + data)[-256:]
            if prompt.search(buf):
                stream.sendall(passphrase.encode() + b"\n")
                sent = True
PY
	SERIAL_HELPER_PID=$!
fi
log "booting the installed disk ($ACCEL)"
# shellcheck disable=SC2086
if [ "$MODE" = luks ]; then
	# shellcheck disable=SC2086
	sudo qemu-system-x86_64 $ACCEL -m 2048 -smp 2 -vga std \
		-drive file="$DISK",format=raw,if=virtio \
		-display none -chardev socket,id=serial,path="$SERIAL_SOCKET",server=on,wait=off \
		-serial chardev:serial -qmp unix:"$WORK/qmp.sock",server,nowait \
		-runas "$(id -un)" -daemonize -pidfile "$WORK/qemu.pid"
else
	# shellcheck disable=SC2086
	sudo qemu-system-x86_64 $ACCEL -m 2048 -smp 2 -vga std \
		-drive file="$DISK",format=raw,if=virtio \
		-display none -serial file:"$OUT/serial.log" \
		-daemonize -pidfile "$WORK/qemu.pid"
fi

booted=0
for i in $(seq 1 120); do
	sleep 2
	if sudo grep -qaE "runit: enter stage: /etc/runit/2|Adding .* swap on /dev/zram0" "$OUT/serial.log" 2>/dev/null; then
		log "installed system reached runit stage 2 after ~$((i * 2))s"
		booted=1
		break
	fi
	if sudo grep -qaE "Kernel panic|dracut-initqueue.*timeout|Could not boot|emergency shell" "$OUT/serial.log" 2>/dev/null; then
		break
	fi
done
sudo chmod a+r "$OUT/serial.log" 2>/dev/null || true
echo "== serial (last 60 lines) =="
tail -n 60 "$OUT/serial.log" 2>/dev/null || true
if [ "$booted" -ne 1 ]; then
	echo "::error::the installed system did not reach runit stage 2"
	exit 1
fi

if [ "$MODE" = plain ]; then
	# ── 4. Start the snapshot from the boot menu ────────────────────────────
	QPID=$(sudo cat "$WORK/qemu.pid")
	sudo kill "$QPID"
	for _ in $(seq 1 20); do sudo kill -0 "$QPID" 2>/dev/null || break; sleep 0.5; done
	LOOP=$(sudo losetup -fP --show "$DISK")
	sudo mount -o subvol=@ "$LOOP$SYS" "$TARGET_MNT"
	printf 'set default="Toren Linux snapshots>Toren Linux (snapshot %s)"\n' "$SNAP" | sudo tee -a "$GRUB_CFG" >/dev/null
	sudo umount "$TARGET_MNT"
	sudo losetup -d "$LOOP"
	LOOP=""
	log "booting the snapshot"
	# shellcheck disable=SC2086
	sudo qemu-system-x86_64 $ACCEL -m 2048 -smp 2 -vga std \
		-drive file="$DISK",format=raw,if=virtio \
		-display none -serial file:"$OUT/serial-snapshot.log" \
		-daemonize -pidfile "$WORK/qemu.pid"
	for _ in $(seq 1 120); do
		sleep 2
		! sudo grep -qaE "TOREN-CI snapshot root: [a-z0-9]+ (writable|read-only)" "$OUT/serial-snapshot.log" 2>/dev/null || break
		! sudo grep -qaE "Kernel panic|emergency shell" "$OUT/serial-snapshot.log" 2>/dev/null || break
	done
	sudo chmod a+r "$OUT/serial-snapshot.log" 2>/dev/null || true
	echo "== serial, snapshot (last 60 lines) =="
	tail -n 60 "$OUT/serial-snapshot.log" 2>/dev/null || true
	grep -qa "TOREN-CI snapshot root: overlay writable" "$OUT/serial-snapshot.log" || {
		echo "::error::the snapshot did not start to a usable system"
		exit 1
	}
	log "the snapshot starts from the boot menu, with a writable root"

	# ── 5. The system does not come up: toren-boot-guard starts the snapshot ──
	stop_vm() {
		QPID=$(sudo cat "$WORK/qemu.pid")
		sudo kill "$QPID"
		for _ in $(seq 1 20); do sudo kill -0 "$QPID" 2>/dev/null || break; sleep 0.5; done
	}
	open_disk() {
		LOOP=$(sudo losetup -fP --show "$DISK")
		sudo mount -o subvol=@ "$LOOP$SYS" "$TARGET_MNT"
	}
	close_disk() {
		sudo umount "$TARGET_MNT"
		sudo losetup -d "$LOOP"
		LOOP=""
	}
	stop_vm
	open_disk
	sudo sed -i '/^set default="Toren Linux snapshots>/d' "$GRUB_CFG"
	sudo rm -f "$TARGET_MNT/etc/runit/runsvdir/default/seatd" "$TARGET_MNT/etc/runit/runsvdir/default/toren-sysd"
	sudo mkdir -p "$TARGET_MNT/var/lib/toren"
	printf 'status=degraded\nfailed_count=2\n' | sudo tee "$TARGET_MNT/var/lib/toren/boot-status" >/dev/null
	close_disk
	log "booting a system without its core services"
	# shellcheck disable=SC2086
	sudo qemu-system-x86_64 $ACCEL -m 2048 -smp 2 -vga std \
		-drive file="$DISK",format=raw,if=virtio \
		-display none -serial file:"$OUT/serial-rescue.log" \
		-daemonize -pidfile "$WORK/qemu.pid"
	for _ in $(seq 1 180); do
		sleep 2
		! sudo grep -qaE "TOREN-CI snapshot root: [a-z0-9]+ (writable|read-only)" "$OUT/serial-rescue.log" 2>/dev/null || break
	done
	sleep 45 # the guard gives the services 30 seconds
	stop_vm
	sudo chmod a+r "$OUT/serial-rescue.log" 2>/dev/null || true
	echo "== serial, rescue (last 60 lines) =="
	tail -n 60 "$OUT/serial-rescue.log" 2>/dev/null || true
	open_disk
	echo "== boot-status, boot-rescue, grubenv =="
	sudo cat "$TARGET_MNT/var/lib/toren/boot-status" "$TARGET_MNT/var/lib/toren/boot-rescue" || true
	sudo grep -a next_entry "$TARGET_MNT/boot/grub/grubenv" || true
	rescued=1
	grep -qa "TOREN-CI snapshot root: overlay writable" "$OUT/serial-rescue.log" || { echo "::error::a system that does not come up was not rescued"; rescued=0; }
	sudo grep -qxF "works $SNAP" "$TARGET_MNT/var/lib/toren/boot-rescue" || { echo "::error::the rescue did not note that $SNAP works"; rescued=0; }
	! sudo grep -qa '^next_entry=.' "$TARGET_MNT/boot/grub/grubenv" || { echo "::error::the snapshot would be started at every boot"; rescued=0; }
	close_disk
	[ "$rescued" = 1 ] || exit 1
	log "a system that does not come up is rescued by its newest snapshot"
fi

if [ "$MODE" = luks ]; then
	sleep 40 # the login starts the desktop; a busy runner needs more than half a minute
	sudo python3 - "$WORK/qmp.sock" <<'PY' || true
import json, socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sys.argv[1])
s.recv(1024)
s.sendall(b'{"execute":"qmp_capabilities"}\n')
s.recv(1024)
s.sendall(b'{"execute":"system_powerdown"}\n')
s.recv(1024)
s.close()
PY
	for _ in $(seq 1 20); do
		sudo test -f "$WORK/qemu.pid" || break
		QPID=$(sudo cat "$WORK/qemu.pid" 2>/dev/null || true)
		[ -n "$QPID" ] && sudo kill -0 "$QPID" 2>/dev/null || break
		sleep 1
	done
	QPID=$(sudo cat "$WORK/qemu.pid" 2>/dev/null || true)
	if [ -n "$QPID" ]; then
		sudo kill "$QPID" 2>/dev/null || true
		sudo rm -f "$WORK/qemu.pid"
		sleep 2
	fi
	LOOP=$(sudo losetup -fP --show "$DISK")
	printf '%s' "$PASSPHRASE" | sudo cryptsetup open --key-file=- "${LOOP}p2" toren_ci_verify
	sudo mount -o subvol=@home /dev/mapper/toren_ci_verify "$TARGET_MNT"
	SESSION_LOG="$TARGET_MNT/$USER_NAME/.local/state/toren/session.log"
	echo "== session.log =="
	sudo cat "$SESSION_LOG" 2>/dev/null || true
	if ! sudo test -s "$SESSION_LOG"; then
		sudo umount "$TARGET_MNT" 2>/dev/null || true
		sudo cryptsetup close toren_ci_verify 2>/dev/null || true
		sudo losetup -d "$LOOP" 2>/dev/null || true
		LOOP=""
		echo "::error::autologin did not start toren-session (missing $SESSION_LOG)"
		exit 1
	fi
	sudo umount "$TARGET_MNT"
	sudo cryptsetup close toren_ci_verify
	sudo losetup -d "$LOOP"
	LOOP=""
fi
