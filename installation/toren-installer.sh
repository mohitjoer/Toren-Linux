#!/bin/sh
# Toren Linux Guided System Installer
# Sleek, interactive system installer with automatic drive detection,
# Btrfs/ext4 support, subvolume setup, and hybrid UEFI/BIOS bootloader.
set -eu

DUAL_BOOT=0
DRY_RUN=0
PROBE_DISK=""
INSPECT_PART=""
REINSTALL=0
TOREN_PART=""
KEEP_APPS=1
SKIP_APPS=""
SHRINK_PART=""
SHRINK_TO_MB=""
ENCRYPT_ARG=""
TARGET_DISK_ARG=""
CONFIG_ARG=""
FETCH_KERNEL=0

while [ $# -gt 0 ]; do
	case "$1" in
		--dual-boot|--alongside)
			DUAL_BOOT=1
			shift
			;;
		--wipe|--clean)
			DUAL_BOOT=0
			shift
			;;
		--dry-run)
			DRY_RUN=1
			shift
			;;
		--encrypt)
			ENCRYPT_ARG=1
			shift
			;;
		--no-encrypt)
			ENCRYPT_ARG=0
			shift
			;;
		--config)
			if [ $# -lt 2 ]; then
				echo "Error: --config requires a file argument" >&2
				exit 1
			fi
			CONFIG_ARG="$2"
			shift 2
			;;
		--config=*)
			CONFIG_ARG="${1#*=}"
			shift
			;;
		--probe)
			if [ $# -lt 2 ]; then
				echo "Error: --probe requires a disk argument" >&2
				exit 1
			fi
			PROBE_DISK="$2"
			shift 2
			;;
		--inspect-toren)
			if [ $# -lt 2 ]; then
				echo "Error: --inspect-toren requires a partition argument" >&2
				exit 1
			fi
			INSPECT_PART="$2"
			shift 2
			;;
		--fetch-kernel)
			FETCH_KERNEL=1
			shift
			;;
		-h|--help|help)
			echo "Usage: toren-installer [options] [TARGET_DISK]"
			echo "Options:"
			echo "  --config FILE          unattended answer file (YAML or key=value)"
			echo "  --alongside            install alongside existing OS in free space"
			echo "  --dual-boot            alias for --alongside"
			echo "  --wipe                 erase entire disk (clean installation)"
			echo "  --dry-run              print installation plan without making changes"
			echo "  --encrypt              enable LUKS2 root filesystem encryption"
			echo "  --no-encrypt           disable encryption"
			echo "  --probe DISK           describe DISK as JSON (other systems, free space,"
			echo "                         partitions that can be shrunk) and change nothing"
			echo ""
			echo "  --inspect-toren PART   describe the Toren on PART as JSON and change nothing"
			echo "                         (the passphrase of an encrypted one is read from input)"
			echo ""
			echo "  --fetch-kernel         download the newest kernel into the live system's memory,"
			echo "                         so that an install that wants it does not wait for it"
			echo ""
			echo "Answer-file key for the Linux kernel:"
			echo "  kernel: standard | newest  newest is downloaded, and starts by default; without"
			echo "                             internet the standard one is used (the default)"
			echo ""
			echo "Answer-file keys to replace the system and keep the files (mode: reinstall):"
			echo "  toren_partition: /dev/X    the Toren partition; luks_password unlocks it"
			echo "  user: NAME                 whose account is the main one (default: the first)"
			echo "  keep_apps: no              do not install the added apps again"
			echo "  skip_apps: a b             leave these out"
			echo ""
			echo "Answer-file keys for alongside installs that make room first:"
			echo "  shrink_partition: /dev/X   an NTFS or ext4 partition on the target disk"
			echo "  shrink_to_mb: N            its new size in MiB; the space freed holds Toren"
			exit 0
			;;
		-*)
			echo "Unknown option: $1" >&2
			echo "Usage: toren-installer [--config FILE] [--alongside] [--dry-run] [--encrypt|--no-encrypt] [TARGET_DISK]" >&2
			exit 1
			;;
		*)
			if [ -z "$TARGET_DISK_ARG" ]; then
				TARGET_DISK_ARG="$1"
			fi
			shift
			;;
	esac
done

# Answer file parsing (unattended configuration)
CFG_DISK=""
CFG_MODE=""
CFG_FS=""
CFG_ENCRYPT=""
CFG_LUKS_PASS=""
CFG_LUKS_PASS_FILE=""
CFG_HOSTNAME=""
CFG_USER=""
CFG_PASS=""
CFG_PASS_HASH=""
CFG_ROOT_PASS=""
CFG_LOCK_ROOT=""
CFG_TIMEZONE=""
CFG_LOCALE=""
CFG_KEYMAP=""
CFG_TIME_FORMAT=""
CFG_DATE_FORMAT=""
CFG_KERNEL=""

get_answer_val() {
	k="$1"
	f="$2"
	[ -f "$f" ] || return 0
	val=$(grep -E "^[[:space:]]*${k}[[:space:]]*[:=]" "$f" 2>/dev/null | head -n1 | sed -E "s/^[[:space:]]*${k}[[:space:]]*[:=][[:space:]]*//; s/^[\"']//; s/[\"'][[:space:]]*$//" || true)
	printf '%s' "$val"
}

# A password may start with a space or hold quotes, which the reader above
# strips. The graphical installer sends its passwords in base64 instead.
get_answer_b64() {
	get_answer_val "$1" "$2" | base64 -d 2>/dev/null || true
}

if [ -n "$CONFIG_ARG" ]; then
	if [ ! -f "$CONFIG_ARG" ]; then
		echo "Error: configuration answer file not found: $CONFIG_ARG" >&2
		exit 1
	fi
	CFG_DISK=$(get_answer_val "disk" "$CONFIG_ARG")
	CFG_MODE=$(get_answer_val "mode" "$CONFIG_ARG")
	CFG_FS=$(get_answer_val "filesystem" "$CONFIG_ARG")
	CFG_ENCRYPT=$(get_answer_val "encryption" "$CONFIG_ARG")
	CFG_LUKS_PASS=$(get_answer_b64 "luks_password_b64" "$CONFIG_ARG")
	[ -n "$CFG_LUKS_PASS" ] || CFG_LUKS_PASS=$(get_answer_val "luks_password" "$CONFIG_ARG")
	CFG_LUKS_PASS_FILE=$(get_answer_val "luks_passphrase_file" "$CONFIG_ARG")
	CFG_HOSTNAME=$(get_answer_val "hostname" "$CONFIG_ARG")
	CFG_USER=$(get_answer_val "user" "$CONFIG_ARG")
	[ -z "$CFG_USER" ] && CFG_USER=$(get_answer_val "username" "$CONFIG_ARG")
	CFG_PASS=$(get_answer_b64 "password_b64" "$CONFIG_ARG")
	[ -n "$CFG_PASS" ] || CFG_PASS=$(get_answer_val "password" "$CONFIG_ARG")
	CFG_PASS_HASH=$(get_answer_val "password_hash" "$CONFIG_ARG")
	CFG_ROOT_PASS=$(get_answer_val "root_password" "$CONFIG_ARG")
	CFG_LOCK_ROOT=$(get_answer_val "lock_root" "$CONFIG_ARG")
	CFG_TIMEZONE=$(get_answer_val "timezone" "$CONFIG_ARG")
	CFG_LOCALE=$(get_answer_val "locale" "$CONFIG_ARG")
	CFG_TIME_FORMAT=$(get_answer_val "time_format" "$CONFIG_ARG")
	CFG_DATE_FORMAT=$(get_answer_val "date_format" "$CONFIG_ARG")
	CFG_KERNEL=$(get_answer_val "kernel" "$CONFIG_ARG")
	SHRINK_PART=$(get_answer_val "shrink_partition" "$CONFIG_ARG")
	SHRINK_TO_MB=$(get_answer_val "shrink_to_mb" "$CONFIG_ARG")
	CFG_KEYMAP=$(get_answer_val "keyboard" "$CONFIG_ARG")
	[ -z "$CFG_KEYMAP" ] && CFG_KEYMAP=$(get_answer_val "keymap" "$CONFIG_ARG")

	[ -n "$CFG_DISK" ] && TARGET_DISK_ARG="$CFG_DISK"
	case "$CFG_MODE" in
		alongside|dual-boot) DUAL_BOOT=1 ;;
		wipe|clean) DUAL_BOOT=0 ;;
		reinstall) DUAL_BOOT=0 REINSTALL=1 ;;
		'') ;;
		# An unknown word must never end up meaning "erase the disk"
		*) echo "Error: unknown mode in the answer file: $CFG_MODE" >&2; exit 1 ;;
	esac
	TOREN_PART=$(get_answer_val "toren_partition" "$CONFIG_ARG")
	SKIP_APPS=$(get_answer_val "skip_apps" "$CONFIG_ARG")
	case "$(get_answer_val "keep_apps" "$CONFIG_ARG")" in no|false|0) KEEP_APPS=0 ;; esac
	case "$CFG_ENCRYPT" in
		yes|true|1) ENCRYPT_ARG=1 ;;
		no|false|0) ENCRYPT_ARG=0 ;;
	esac
fi

# ── The newest kernel, downloaded while the questions are answered ────────────
KERNEL_CACHE=${TOREN_KERNEL_CACHE:-/var/cache/toren-kernel}
if [ "$FETCH_KERNEL" -eq 1 ]; then
	mkdir -p "$KERNEL_CACHE"
	exec 8>"$KERNEL_CACHE/lock"
	flock 8
	# Only what is missing here: xbps-install --download-only would also fetch
	# every package the kernel depends on, installed or not, firmware included.
	xbps-install -S >/dev/null 2>&1 || exit 1
	xbps-install -n linux-mainline | while read -r pkg action arch repo _; do
		[ "$action" = install ] || continue
		for file in "$pkg.$arch.xbps.sig2" "$pkg.$arch.xbps"; do
			[ ! -s "$KERNEL_CACHE/$file" ] || continue
			curl -fsSL --retry 3 --max-time 1500 -o "$KERNEL_CACHE/$file.part" "$repo/$file" || exit 1
			mv "$KERNEL_CACHE/$file.part" "$KERNEL_CACHE/$file"
		done
	done
	exit $?
fi

# ── Probe: what is on a disk, for the graphical installer ─────────────────────
# Read-only. Prints one JSON object: the boot mode, the partition table, the
# largest free gap, the other systems os-prober finds there, and the NTFS and
# ext4 partitions with the smallest size each could be shrunk to.
json_str() {
	printf '"%s"' "$(printf '%s' "$1" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g')"
}

# The smallest size, in MiB, a partition's filesystem can be shrunk to, or
# nothing (with the reason on stderr) when it cannot be shrunk.
fs_min_mb() {
	dev="$1"
	fstype=$(blkid -s TYPE -o value "$dev" 2>/dev/null || true)
	case "$fstype" in
		ntfs)
			command -v ntfsresize >/dev/null 2>&1 || { echo "ntfsresize is missing" >&2; return 1; }
			info=$(ntfsresize --info --no-progress-bar "$dev" 2>&1) || {
				if echo "$info" | grep -qiE "hibernat|unclean|fast restart|chkdsk|inconsistent"; then
					echo "Windows did not shut down fully: turn off Fast Startup, then shut down Windows" >&2
				else
					echo "ntfsresize cannot read this partition" >&2
				fi
				return 1
			}
			bytes=$(echo "$info" | sed -n 's/.*resize at \([0-9][0-9]*\) bytes.*/\1/p' | head -n1)
			[ -n "$bytes" ] || { echo "ntfsresize gave no minimum size" >&2; return 1; }
			echo $(((bytes + 1048575) / 1048576))
			;;
		ext4)
			command -v resize2fs >/dev/null 2>&1 || { echo "resize2fs is missing" >&2; return 1; }
			blocks=$(resize2fs -P "$dev" 2>/dev/null | sed -n 's/.*minimum size of the filesystem: \([0-9][0-9]*\).*/\1/p')
			bsize=$(dumpe2fs -h "$dev" 2>/dev/null | sed -n 's/^Block size:[[:space:]]*\([0-9][0-9]*\).*/\1/p')
			[ -n "$blocks" ] && [ -n "$bsize" ] || { echo "resize2fs gave no minimum size" >&2; return 1; }
			echo $(((blocks * bsize + 1048575) / 1048576))
			;;
		*)
			echo "only NTFS and ext4 partitions can be shrunk" >&2
			return 1
			;;
	esac
}

# Room left above the smallest size, so the other system still has space to
# work in after the shrink: 10% of what it holds, and never under 2 GiB.
shrink_headroom_mb() {
	h=$(($1 / 10))
	[ "$h" -lt 2048 ] && h=2048
	echo "$h"
}

probe_disk() {
	disk="$1"
	if [ ! -b "$disk" ]; then
		echo "{\"error\": $(json_str "not a block device: $disk")}"
		return 1
	fi
	uefi=false
	[ -d /sys/firmware/efi ] && uefi=true
	ptable=$(parted -s "$disk" print 2>/dev/null | awk -F': ' '/^Partition Table:/ {print $2}' || true)
	free_mb=$(parted -s "$disk" unit MiB print free 2>/dev/null | awk '/Free Space/ { sz = $3; sub(/MiB/, "", sz); if (sz + 0 > m) m = sz + 0 } END { printf "%d", m }' || true)

	# Other systems on this disk (os-prober finds them on every disk; keep this one's).
	systems=""
	if command -v os-prober >/dev/null 2>&1; then
		os_prober_tmp="/tmp/toren-probe-os.$$"
		os-prober 2>/dev/null | while IFS= read -r line; do
			pdev=${line%%:*}
			pdev=${pdev%%@*}
			case "$(lsblk -no PKNAME "$pdev" 2>/dev/null | head -n1)" in
				"${disk##*/}") ;;
				*) continue ;;
			esac
			rest=${line#*:}
			long=${rest%%:*}
			kind=${line##*:}
			printf '{"device": %s, "name": %s, "kind": %s}\n' "$(json_str "$pdev")" "$(json_str "$long")" "$(json_str "$kind")"
		done >"$os_prober_tmp" || true
		systems=$(paste -sd, "$os_prober_tmp" 2>/dev/null || true)
		rm -f "$os_prober_tmp"
	fi

	# All partitions on this disk (so the UI can show the layout and which ones
	# can be shrunk to make room).
	parts=""
	for name in $(lsblk -lno NAME,TYPE "$disk" 2>/dev/null | awk '$2 == "part" {print $1}'); do
		dev="/dev/$name"
		fstype=$(blkid -s TYPE -o value "$dev" 2>/dev/null || true)
		size_mb=$(($(cat "/sys/class/block/$name/size" 2>/dev/null || echo 0) * 512 / 1048576))
		label=$(blkid -s LABEL -o value "$dev" 2>/dev/null || true)
		[ -n "$label" ] || label=$(blkid -s PARTLABEL -o value "$dev" 2>/dev/null || true)
		mounted=false
		[ -n "$(lsblk -no MOUNTPOINTS "$dev" 2>/dev/null | tr -d '[:space:]')" ] && mounted=true
		reason=""
		min_mb=0
		case "$fstype" in
			ntfs | ext4)
				if [ "$mounted" = true ]; then
					reason="it is in use (mounted)"
				elif ! min_mb=$(fs_min_mb "$dev" 2>"/tmp/toren-probe-err.$$"); then
					reason=$(cat "/tmp/toren-probe-err.$$" 2>/dev/null || true)
					[ -n "$reason" ] || reason="could not inspect filesystem"
					min_mb=0
				fi
				rm -f "/tmp/toren-probe-err.$$"
				;;
			BitLocker)
				reason="BitLocker encrypted (shrink it inside Windows first)"
				;;
			crypto_LUKS)
				reason="LUKS encrypted (shrink it before installing)"
				;;
			vfat | fat32)
				reason="EFI/FAT partition (cannot be shrunk here)"
				;;
			swap)
				reason="swap partition"
				;;
			"")
				reason="unformatted or unknown filesystem"
				;;
			*)
				reason="only NTFS and ext4 partitions can be shrunk here ($fstype)"
				;;
		esac
		keep_mb=0
		[ "$min_mb" -gt 0 ] && keep_mb=$((min_mb + $(shrink_headroom_mb "$min_mb")))
		if [ -z "$reason" ] && [ $((size_mb - keep_mb)) -lt 20480 ]; then
			reason="not enough free room inside it for Toren (needs 20 GiB)"
		fi
		entry=$(printf '{"device": %s, "fs": %s, "label": %s, "sizeMiB": %d, "keepMiB": %d, "shrinkable": %s, "reason": %s}' \
			"$(json_str "$dev")" "$(json_str "$fstype")" "$(json_str "$label")" "$size_mb" "$keep_mb" \
			"$([ -z "$reason" ] && echo true || echo false)" "$(json_str "$reason")")
		parts="${parts:+$parts,}$entry"
	done

	printf '{"uefi": %s, "ptable": %s, "largestFreeMiB": %d, "systems": [%s], "partitions": [%s]}\n' \
		"$uefi" "$(json_str "$ptable")" "${free_mb:-0}" "$systems" "$parts"
}

# ── Reinstall: a new system, the same files ──────────────────────────────────
# The installer puts the system in one Btrfs subvolume (@) and the files of
# every account in another (@home). A reinstall builds the new system beside
# the old one, as @new, while @home is not even mounted, and exchanges the two
# at the end. Until then nothing of the old system has changed; afterwards it
# is still there, as @before-reinstall-<time>.
REINSTALL_NEED_MB=10240
RS_DIR=""          # what was read from the old system
RS_TOP=""          # where the whole file system is mounted
RS_OLD=""          # the name the old system was given
RS_SWAPPED=0       # the two changed places
RS_LUKS=0          # we opened the encryption

rs_say() { echo "$1" >&2; }

# Mounts the file system of $1 at $RS_TOP. $2 is ro or rw; $3 the passphrase.
rs_open() {
	part="$1"; how="$2"
	[ -b "$part" ] || { rs_say "$part is not a partition"; return 1; }
	[ -z "$(lsblk -no MOUNTPOINTS "$part" 2>/dev/null | tr -d '[:space:]')" ] ||
		{ rs_say "$part is in use; close what has it open first"; return 1; }
	rs_dev="$part"
	if [ "$(blkid -p -s TYPE -o value "$part" 2>/dev/null)" = crypto_LUKS ]; then
		[ ! -e /dev/mapper/toren_root ] || { rs_say "an encrypted drive is already open"; return 1; }
		ro_flag=""
		[ "$how" = rw ] || ro_flag="--readonly"
		# shellcheck disable=SC2086
		printf '%s' "$3" | cryptsetup open $ro_flag --key-file=- "$part" toren_root 2>/dev/null ||
			{ rs_say "wrong passphrase"; return 1; }
		RS_LUKS=1
		rs_dev=/dev/mapper/toren_root
	fi
	[ "$(blkid -p -s TYPE -o value "$rs_dev" 2>/dev/null)" = btrfs ] ||
		{ rs_say "this Toren does not use Btrfs, so its files are not kept apart from the system"; return 1; }
	RS_TOP=$(mktemp -d /mnt/toren-old.XXXXXX) || return 1
	mount -t btrfs -o "$how,subvolid=5" "$rs_dev" "$RS_TOP" || { rs_say "$part cannot be opened"; return 1; }
	{ grep -qE '^ID="?toren"?$' "$RS_TOP/@/etc/os-release" 2>/dev/null && [ -f "$RS_TOP/@/etc/shadow" ]; } ||
		{ rs_say "there is no Toren on $part"; return 1; }
	btrfs subvolume show "$RS_TOP/@home" >/dev/null 2>&1 ||
		{ rs_say "the files on $part are not kept apart from the system"; return 1; }
}

rs_close() {
	if [ -n "$RS_TOP" ]; then
		umount "$RS_TOP" 2>/dev/null || true
		rmdir "$RS_TOP" 2>/dev/null || true
		RS_TOP=""
	fi
	if [ "$RS_LUKS" -eq 1 ]; then
		cryptsetup close toren_root 2>/dev/null || true
		RS_LUKS=0
	fi
}

# The people of the old system: accounts with a home folder that is still there.
rs_people() {
	awk -F: '$3 >= 1000 && $3 < 60000 { print $1 ":" $3 ":" $4 ":" $6 ":" $7 }' "$RS_TOP/@/etc/passwd" | sort -t: -k2,2n |
		while IFS=: read -r who uid gid dir login_shell; do
			[ "$dir" = "/home/$who" ] && [ -d "$RS_TOP/@home/$who" ] && [ ! -L "$RS_TOP/@home/$who" ] || continue
			printf '%s:%s:%s:%s\n' "$who" "$uid" "$gid" "$login_shell"
		done
}

# The packages somebody added: installed by hand there, and not part of Toren.
rs_apps() {
	here=$(mktemp) || return 0
	xbps-query -l 2>/dev/null | awk '{ print $2 }' | sed 's/-[^-]*$//' | sort -u >"$here"
	xbps-query -r "$RS_TOP/@" -m 2>/dev/null | sed 's/-[^-]*$//' | sort -u | comm -23 - "$here" |
		grep -E '^[A-Za-z0-9][A-Za-z0-9._+-]*$' | grep -vE '^(linux[0-9.]*(-headers)?|base-system|base-live|toren-.*)$' || true
	rm -f "$here"
}

rs_flatpaks() { ls "$RS_TOP/@/var/lib/flatpak/app" 2>/dev/null || true; }
rs_free_mb() { df -m --output=avail "$RS_TOP" 2>/dev/null | tail -n1 | tr -d ' '; }
json_list() { while IFS= read -r item; do [ -z "$item" ] || json_str "$item"; [ -z "$item" ] || echo; done | paste -sd, -; }

inspect_toren() {
	pass=$(cat)
	trap rs_close EXIT INT TERM
	why=$(mktemp)
	if ! rs_open "$1" ro "$pass" 2>"$why"; then
		printf '{"error": %s}\n' "$(json_str "$(tail -n1 "$why")")"
		rm -f "$why"
		return 0
	fi
	rm -f "$why"
	printf '{"hostname": %s, "users": [%s], "apps": [%s], "flatpaks": [%s], "freeMiB": %d, "needMiB": %d}\n' \
		"$(json_str "$(head -n1 "$RS_TOP/@/etc/hostname" 2>/dev/null)")" \
		"$(rs_people | cut -d: -f1 | json_list)" "$(rs_apps | json_list)" "$(rs_flatpaks | json_list)" \
		"$(rs_free_mb)" "$REINSTALL_NEED_MB"
}

# Everything that can stop a reinstall is found here, with the old system
# mounted read-only. What the new one needs to know is copied to $RS_DIR.
reinstall_check() {
	no() { rs_close; bad_answer "$1"; }
	[ -n "$TOREN_PART" ] || no "no Toren partition was named."
	[ -b "$TOREN_PART" ] || no "$TOREN_PART is not a partition."
	lsblk -rnpo NAME "$TARGET_DISK" | grep -qx "$TOREN_PART" || no "$TOREN_PART is not on $TARGET_DISK."
	ENCRYPT_DISK=0
	[ "$(blkid -p -s TYPE -o value "$TOREN_PART" 2>/dev/null)" != crypto_LUKS ] || ENCRYPT_DISK=1
	rs_open "$TOREN_PART" ro "$LUKS_PASS" || no "the old Toren could not be opened; nothing was changed."

	RS_DIR=$(mktemp -d /run/toren-reinstall.XXXXXX)
	chmod 0700 "$RS_DIR"
	old="$RS_TOP/@"
	rs_people >"$RS_DIR/people"
	[ -s "$RS_DIR/people" ] || no "no account with a home folder was found on $TOREN_PART."
	[ -n "$CFG_USER" ] || CFG_USER=$(head -n1 "$RS_DIR/people" | cut -d: -f1)
	grep -q "^$CFG_USER:" "$RS_DIR/people" || no "'$CFG_USER' has no account on the old system."
	cp "$old/etc/shadow" "$old/etc/group" "$RS_DIR/"
	CFG_PASS_HASH=$(awk -F: -v u="$CFG_USER" '$1 == u { print $2; exit }' "$RS_DIR/shadow")
	case "$CFG_PASS_HASH" in '' | '!'* | '*'*) no "the account '$CFG_USER' has no password on the old system." ;; esac
	free=$(rs_free_mb)
	[ "${free:-0}" -ge "$REINSTALL_NEED_MB" ] ||
		no "$TOREN_PART has ${free:-0} MiB free; the new system needs $REINSTALL_NEED_MB MiB beside the old one."

	CFG_HOSTNAME=$(head -n1 "$old/etc/hostname" 2>/dev/null || true)
	[ -n "$CFG_HOSTNAME" ] || CFG_HOSTNAME=toren
	CFG_TIMEZONE=$(readlink "$old/etc/localtime" 2>/dev/null | sed 's#.*/zoneinfo/##' || true)
	CFG_LOCALE=$(sed -n 's/^LANG="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$old/etc/locale.conf" 2>/dev/null | head -n1 || true)
	CFG_KEYMAP="" CFG_TIME_FORMAT="" CFG_DATE_FORMAT="" CFG_FS=btrfs FS_CHOICE=1
	sed -n 's/^KEYMAP="\{0,1\}\([A-Za-z0-9_-]*\)"\{0,1\}$/\1/p' "$old/etc/rc.conf" 2>/dev/null | head -n1 >"$RS_DIR/keymap" || true
	rs_apps >"$RS_DIR/apps"

	# The partitions it starts from, by the IDs in its own table.
	fstab_dev() {
		id=$(awk -v at="$1" '$2 == at { print $1; exit }' "$old/etc/fstab" 2>/dev/null)
		case "$id" in UUID=*) blkid -U "${id#UUID=}" 2>/dev/null || true ;; /dev/*) echo "$id" ;; esac
	}
	PART_EFI=$(fstab_dev /boot/efi)
	PART_BOOT=$(fstab_dev /boot)
	if [ "$IS_UEFI" -eq 1 ] && [ -z "$PART_EFI" ]; then
		no "the old Toren starts in Legacy BIOS mode. Start this USB stick in that mode too."
	fi
	if [ "$IS_UEFI" -eq 0 ] && [ -n "$PART_EFI" ]; then
		no "the old Toren starts in UEFI mode. Start this USB stick from its UEFI entry."
	fi
	if [ "$ENCRYPT_DISK" -eq 1 ] && [ -z "$PART_BOOT" ]; then
		no "the /boot partition of the old Toren was not found."
	fi
	for p in $PART_EFI $PART_BOOT; do
		[ -z "$(lsblk -no MOUNTPOINTS "$p" 2>/dev/null | tr -d '[:space:]')" ] || no "$p is in use; close what has it open first."
	done
	rs_close
}

# The new system's own subvolume. @home stays unmounted until every file is in
# place and the live session's own accounts are gone.
reinstall_begin() {
	rs_open "$TOREN_PART" rw "$LUKS_PASS" || { echo "ERROR: $TOREN_PART could not be opened again" >&2; exit 1; }
	PART_ROOT_RAW="$TOREN_PART"
	PART_ROOT_FS="$rs_dev"
	FS_TYPE=btrfs
	BTRFS_BASE_OPTS="defaults,noatime,compress=zstd:1"
	# Left by an attempt that lost power; it never became the system.
	[ ! -d "$RS_TOP/@new" ] || btrfs subvolume delete "$RS_TOP/@new" >/dev/null
	btrfs subvolume create "$RS_TOP/@new" >/dev/null
	mount -t btrfs -o "$BTRFS_BASE_OPTS,subvol=@new" "$PART_ROOT_FS" "$TARGET_DIR"
	mkdir -p "$TARGET_DIR/home" "$TARGET_DIR/.snapshots"
}

# After the copy, before the first account: now the files come in.
reinstall_accounts() {
	[ -d "$RS_TOP/@snapshots" ] || btrfs subvolume create "$RS_TOP/@snapshots" >/dev/null
	mount -t btrfs -o "$BTRFS_BASE_OPTS,subvol=@home" "$PART_ROOT_FS" "$TARGET_DIR/home"
	mount -t btrfs -o "$BTRFS_BASE_OPTS,subvol=@snapshots" "$PART_ROOT_FS" "$TARGET_DIR/.snapshots"
	# The same numbers as before, or the files would belong to somebody else.
	while IFS=: read -r who uid gid login_shell; do
		gname=$(awk -F: -v g="$gid" '$3 == g { print $1; exit }' "$RS_DIR/group")
		[ -n "$gname" ] || gname="$who"
		if ! chroot "$TARGET_DIR" getent group "$gid" >/dev/null 2>&1; then
			! chroot "$TARGET_DIR" getent group "$gname" >/dev/null 2>&1 || gname="$gname-$gid"
			chroot "$TARGET_DIR" groupadd -g "$gid" "$gname"
		fi
		[ -x "$TARGET_DIR$login_shell" ] || login_shell=/bin/zsh
		chroot "$TARGET_DIR" useradd -M -d "/home/$who" -s "$login_shell" -u "$uid" -g "$gid" "$who"
		hash=$(awk -F: -v u="$who" '$1 == u { print $2; exit }' "$RS_DIR/shadow")
		[ -z "$hash" ] || chroot "$TARGET_DIR" usermod -p "$hash" "$who"
		for g in $(awk -F: -v u="$who" '{ n = split($4, m, ","); for (i = 1; i <= n; i++) if (m[i] == u) print $1 }' "$RS_DIR/group"); do
			# earlier versions put everybody in these (see migrations/system)
			case "$g" in input | docker) continue ;; esac
			! chroot "$TARGET_DIR" getent group "$g" >/dev/null 2>&1 || chroot "$TARGET_DIR" usermod -aG "$g" "$who"
		done
	done <"$RS_DIR/people"
}

# What belongs to the computer rather than to the system.
reinstall_settings() {
	old="$RS_TOP/@"
	for f in etc/NetworkManager/system-connections var/lib/bluetooth etc/default/keyboard etc/machine-id \
		etc/toren/channel etc/toren/firewall.json etc/toren/firewall.d etc/toren/greeter-wallpaper \
		etc/toren/greeter-wallpaper.mode etc/toren/greeter-wallpaper.source var/lib/toren/greeter srv; do
		[ -e "$old/$f" ] || continue
		mkdir -p "$TARGET_DIR/${f%/*}"
		if [ -d "$old/$f" ]; then
			mkdir -p "$TARGET_DIR/$f"
			cp -a --reflink=auto "$old/$f/." "$TARGET_DIR/$f/"
		else
			cp -a --reflink=auto "$old/$f" "$TARGET_DIR/$f"
		fi
	done
	for f in "$old"/etc/ssh/ssh_host_*; do
		[ -f "$f" ] || continue
		cp -a "$f" "$TARGET_DIR/etc/ssh/"
	done
	map=$(cat "$RS_DIR/keymap" 2>/dev/null || true)
	[ -z "$map" ] || sed -i "s/^#\{0,1\}KEYMAP=.*/KEYMAP=\"$map\"/" "$TARGET_DIR/etc/rc.conf"

	# Flatpak apps are complete in themselves: they come along. Packages are
	# installed anew by toren-restore-apps, once the computer is online.
	[ "$KEEP_APPS" -eq 1 ] || return 0
	if [ -d "$old/var/lib/flatpak/app" ]; then
		mkdir -p "$TARGET_DIR/var/lib/flatpak"
		cp -a --reflink=auto "$old/var/lib/flatpak/." "$TARGET_DIR/var/lib/flatpak/"
	fi
	mkdir -p "$TARGET_DIR/var/lib/toren/reinstall"
	while IFS= read -r app; do
		case " $SKIP_APPS " in *" $app "*) ;; *) printf '%s\n' "$app" ;; esac
	done <"$RS_DIR/apps" >"$TARGET_DIR/var/lib/toren/reinstall/apps"
	# Where those packages came from, and the keys that were trusted for it.
	for f in "$old"/etc/xbps.d/*.conf "$old"/var/db/xbps/keys/*; do
		[ -f "$f" ] || continue
		[ -e "$TARGET_DIR/${f#"$old/"}" ] || cp -a "$f" "$TARGET_DIR/${f#"$old/"}"
	done
}

# The two systems change places. From here on the old one is put back on any
# failure, with its /boot and its boot loader.
reinstall_swap() {
	keep="$RS_TOP/@/.toren-reinstall"
	rm -rf "$keep"
	mkdir -m 0700 "$keep"
	if [ "$ENCRYPT_DISK" -eq 1 ]; then
		RS_BOOT="$RS_DIR/boot"
		mkdir -p "$RS_BOOT" "$keep/boot"
		mount "$PART_BOOT" "$RS_BOOT"
		cp -a "$RS_BOOT/." "$keep/boot/"
	fi
	RS_FALLBACK=0
	if [ "$IS_UEFI" -eq 1 ]; then
		mkdir -p "$RS_DIR/efi" "$keep/efi"
		mount -o ro "$PART_EFI" "$RS_DIR/efi"
		for f in EFI/Toren EFI/BOOT; do
			[ ! -d "$RS_DIR/efi/$f" ] || cp -r "$RS_DIR/efi/$f" "$keep/efi/${f##*/}"
		done
		# The computer's fallback loader is replaced only when it is Toren's.
		if [ ! -e "$RS_DIR/efi/EFI/BOOT/BOOTX64.EFI" ] ||
			cmp -s "$RS_DIR/efi/EFI/BOOT/BOOTX64.EFI" "$RS_DIR/efi/EFI/Toren/grubx64.efi"; then
			RS_FALLBACK=1
		fi
		umount "$RS_DIR/efi"
	fi
	sync
	RS_OLD="@before-reinstall-$(date +%Y%m%d-%H%M%S)"
	RS_SWAPPED=1
	mv "$RS_TOP/@" "$RS_TOP/$RS_OLD"
	mv "$RS_TOP/@new" "$RS_TOP/@"
	date +%s >"$RS_TOP/$RS_OLD/.toren-reinstall/time"
	if [ "$ENCRYPT_DISK" -eq 1 ]; then
		find "$RS_BOOT" -mindepth 1 -maxdepth 1 ! -name lost+found -exec rm -rf {} +
		cp -a "$TARGET_DIR/boot/." "$RS_BOOT/"
		umount "$RS_BOOT"
		find "$TARGET_DIR/boot" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
	fi
	mount_boot_and_efi
}

# Called on every way out. Before the swap there is only @new to remove.
reinstall_undo() {
	[ -n "$RS_TOP" ] || return 0
	umount "$RS_DIR/boot" 2>/dev/null || true
	umount "$RS_DIR/efi" 2>/dev/null || true
	if [ "$RS_SWAPPED" -eq 1 ] && [ -d "$RS_TOP/$RS_OLD" ]; then
		printf "  Putting the old system back...\n"
		[ ! -d "$RS_TOP/@" ] || mv "$RS_TOP/@" "$RS_TOP/@failed-reinstall"
		mv "$RS_TOP/$RS_OLD" "$RS_TOP/@"
		btrfs subvolume delete "$RS_TOP/@failed-reinstall" >/dev/null 2>&1 || true
		keep="$RS_TOP/@/.toren-reinstall"
		if [ -d "$keep/boot" ] && mount "$PART_BOOT" "$RS_DIR/boot"; then
			find "$RS_DIR/boot" -mindepth 1 -maxdepth 1 ! -name lost+found -exec rm -rf {} +
			cp -a "$keep/boot/." "$RS_DIR/boot/" || true
			umount "$RS_DIR/boot"
		fi
		if [ -d "$keep/efi" ] && mount "$PART_EFI" "$RS_DIR/efi"; then
			for d in Toren BOOT; do
				[ ! -d "$keep/efi/$d" ] || cp -r "$keep/efi/$d/." "$RS_DIR/efi/EFI/$d/" || true
			done
			umount "$RS_DIR/efi"
		fi
		RS_SWAPPED=0
		printf "  The old system is back as it was.\n"
	fi
	[ ! -d "$RS_TOP/@new" ] || btrfs subvolume delete "$RS_TOP/@new" >/dev/null 2>&1 || true
	sync
}

reinstall_end() {
	[ "$REINSTALL" -eq 1 ] || return 0
	set +e   # every part of this is worth trying
	reinstall_undo
	rs_close
	[ -z "$RS_DIR" ] || rm -rf --one-file-system "$RS_DIR"
	RS_DIR=""
}

if [ -n "$INSPECT_PART" ]; then
	inspect_toren "$INSPECT_PART"
	exit 0
fi

if [ -n "$PROBE_DISK" ]; then
	probe_disk "$PROBE_DISK"
	exit $?
fi

BOLD=$(printf '\033[1m')
DIM=$(printf '\033[2m')
WHITE=$(printf '\033[1;37m')
GREEN=$(printf '\033[1;32m')
YELLOW=$(printf '\033[1;33m')
RED=$(printf '\033[1;31m')
RESET=$(printf '\033[0m')
CYAN=$(printf '\033[1;36m')

SAVED_STTY=""
if [ -t 0 ]; then
	SAVED_STTY=$(stty -g 2>/dev/null || true)
fi

DISKS_FILE=$(mktemp 2>/dev/null || echo "/tmp/toren-disks.$$")
TARGET_DIR="/mnt/toren-target"

cleanup_installer() {
	exit_code=$?
	# Always restore terminal settings and echo
	if [ -n "$SAVED_STTY" ]; then
		stty "$SAVED_STTY" 2>/dev/null || stty echo 2>/dev/null || true
	else
		stty echo 2>/dev/null || true
	fi
	rm -f "$DISKS_FILE" 2>/dev/null || true
	if [ -d "$TARGET_DIR" ]; then
		# Unmount in reverse order
		umount "$TARGET_DIR/boot/efi" 2>/dev/null || true
		umount "$TARGET_DIR/boot" 2>/dev/null || true
		umount "$TARGET_DIR/sys/firmware/efi/efivars" 2>/dev/null || true
		umount "$TARGET_DIR/run" 2>/dev/null || true
		umount "$TARGET_DIR/sys" 2>/dev/null || true
		umount "$TARGET_DIR/proc" 2>/dev/null || true
		umount "$TARGET_DIR/dev/pts" 2>/dev/null || true
		umount "$TARGET_DIR/dev" 2>/dev/null || true
		umount "$TARGET_DIR/home" 2>/dev/null || true
		umount "$TARGET_DIR/.snapshots" 2>/dev/null || true
		umount "$TARGET_DIR" 2>/dev/null || true
		rmdir "$TARGET_DIR" 2>/dev/null || true
	fi
	if [ -n "${TMP_BTRFS:-}" ] && [ -d "$TMP_BTRFS" ]; then
		umount "$TMP_BTRFS" 2>/dev/null || true
		rmdir "$TMP_BTRFS" 2>/dev/null || true
	fi
	reinstall_end
	if [ -b /dev/mapper/toren_root ] && [ "$REINSTALL" -eq 0 ]; then
		cryptsetup close toren_root 2>/dev/null || true
	fi
	if [ "$exit_code" -ne 0 ] && [ "$DRY_RUN" -eq 0 ]; then
		printf "\n${RED}${BOLD}Installation failed (exit code %s). Cleaned up mounts.${RESET}\n" "$exit_code"
		# Only where someone can press it: the graphical installer keeps this
		# input open, and would wait here for ever without saying it failed.
		if [ -t 0 ]; then
			printf "${WHITE}Press Enter to close...${RESET}"
			read -r _ 2>/dev/null || true
		fi
	fi
}

on_signal() {
	trap - EXIT INT TERM
	if [ -n "$SAVED_STTY" ]; then
		stty "$SAVED_STTY" 2>/dev/null || stty echo 2>/dev/null || true
	else
		stty echo 2>/dev/null || true
	fi
	rm -f "$DISKS_FILE" 2>/dev/null || true
	if [ -d "$TARGET_DIR" ]; then
		umount "$TARGET_DIR/boot/efi" 2>/dev/null || true
		umount "$TARGET_DIR/boot" 2>/dev/null || true
		umount "$TARGET_DIR/sys/firmware/efi/efivars" 2>/dev/null || true
		umount "$TARGET_DIR/run" 2>/dev/null || true
		umount "$TARGET_DIR/sys" 2>/dev/null || true
		umount "$TARGET_DIR/proc" 2>/dev/null || true
		umount "$TARGET_DIR/dev/pts" 2>/dev/null || true
		umount "$TARGET_DIR/dev" 2>/dev/null || true
		umount "$TARGET_DIR/home" 2>/dev/null || true
		umount "$TARGET_DIR/.snapshots" 2>/dev/null || true
		umount "$TARGET_DIR" 2>/dev/null || true
		rmdir "$TARGET_DIR" 2>/dev/null || true
	fi
	if [ -n "${TMP_BTRFS:-}" ] && [ -d "$TMP_BTRFS" ]; then
		umount "$TMP_BTRFS" 2>/dev/null || true
		rmdir "$TMP_BTRFS" 2>/dev/null || true
	fi
	reinstall_end
	if [ -b /dev/mapper/toren_root ] && [ "$REINSTALL" -eq 0 ]; then
		cryptsetup close toren_root 2>/dev/null || true
	fi
	printf "\n"
	exit 130
}

trap on_signal INT TERM
trap cleanup_installer EXIT

clear 2>/dev/null || true

cat <<EOF
${WHITE}╭──────────────────────────────────────────────────────────────╮
│                         ${BOLD}TOREN LINUX${RESET}${WHITE}                          │
│                   Guided System Installer                    │
╰──────────────────────────────────────────────────────────────╯${RESET}

EOF

if [ "$DRY_RUN" -eq 1 ]; then
	printf "${YELLOW}${BOLD}● DRY RUN MODE ACTIVE${RESET} ${DIM}(No disks will be partitioned or modified)${RESET}\n\n"
fi

if [ "$(id -u)" -ne 0 ] && [ "$DRY_RUN" -eq 0 ]; then
	printf "${RED}toren-installer: must be run as root (e.g. sudo toren install)${RESET}\n" >&2
	exit 1
fi

# Pre-flight dependency check
REQUIRED_TOOLS="rsync parted mkfs.vfat mkfs.ext4 mkfs.btrfs grub-install grub-mkconfig blkid"
MISSING_TOOLS=""
for tool in $REQUIRED_TOOLS; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		MISSING_TOOLS="$MISSING_TOOLS $tool"
	fi
done
if [ -n "$MISSING_TOOLS" ] && [ "$DRY_RUN" -eq 0 ]; then
	printf "${RED}Pre-flight error: required installer tool(s) missing:${BOLD}%s${RESET}\n" "$MISSING_TOOLS" >&2
	exit 1
fi

# Pre-flight: Check UEFI firmware vs Legacy BIOS
if [ ! -d /sys/firmware/efi ]; then
	printf "${YELLOW}● Boot Mode:${RESET} ${BOLD}Legacy BIOS${RESET} ${DIM}(MBR/BIOS bootloader will be installed)${RESET}\n\n"
	IS_UEFI=0
else
	printf "${GREEN}● Boot Mode:${RESET} ${BOLD}UEFI (Verified)${RESET} ${DIM}(GRUB EFI 64-bit bootloader)${RESET}\n\n"
	IS_UEFI=1
fi

# Alongside needs UEFI. Say so now, before any question is asked, rather than
# after the user has answered them all (check_alongside_safety repeats it).
if [ "$DUAL_BOOT" -eq 1 ] && [ "$IS_UEFI" -ne 1 ] && [ "$DRY_RUN" -eq 0 ]; then
	printf "${RED}Error: Alongside / dual-boot installation requires UEFI mode, and this live session started in Legacy BIOS mode.${RESET}\n" >&2
	printf "  Restart, open the firmware boot menu and pick the USB entry marked UEFI, with CSM/Legacy boot turned off.\n" >&2
	printf "  In a virtual machine, enable UEFI (EFI/OVMF) firmware. Or choose to erase the disk instead.\n" >&2
	exit 1
fi

# ── STEP 1: Interactive Drive Selection ─────────────────────────────────────
printf "${WHITE}╭──────────────────────────────────────────────────────────────╮
│  ${BOLD}[ STEP 1/5 ]  Target Drive Selection${RESET}${WHITE}                        │
╰──────────────────────────────────────────────────────────────╯${RESET}\n"

rm -f "$DISKS_FILE"
touch "$DISKS_FILE"
idx=1

# The disk the live system runs from (the USB stick), so it is never offered
# or erased. Empty on a system that did not boot from Toren's live image.
LIVE_DISK=""
live_src=$(findmnt -no SOURCE /run/initramfs/live 2>/dev/null | head -n1 || true)
[ -n "$live_src" ] || live_src=$(blkid -L TOREN_LIVE 2>/dev/null | head -n1 || true)
if [ -n "$live_src" ] && [ -b "$live_src" ]; then
	LIVE_DISK=$(lsblk -rsno NAME,TYPE "$live_src" 2>/dev/null | awk '$2 == "disk" { print "/dev/" $1; exit }')
fi

lsblk -d -n -o NAME,SIZE,MODEL 2>/dev/null | grep -v '^zram' | while read -r dname dsize dmodel; do
	[ -z "$dname" ] && continue
	case "$dname" in
		zram*|loop*|sr*|dm-*) continue ;;
	esac
	[ "/dev/$dname" = "$LIVE_DISK" ] && continue
	echo "/dev/$dname" >> "$DISKS_FILE"
	rec_tag=""
	[ "$idx" -eq 1 ] && rec_tag="${DIM}[Recommended]${RESET}"
	printf "  ${WHITE}[%d]${RESET} ${BOLD}/dev/%-10s${RESET} %-8s %-22s %s\n" "$idx" "$dname" "$dsize" "${dmodel:-Disk}" "$rec_tag"
	idx=$((idx + 1))
done

total_disks=$(wc -l < "$DISKS_FILE" 2>/dev/null | tr -d ' ' || echo 0)

if [ "$total_disks" -eq 0 ] && [ -z "$TARGET_DISK_ARG" ] && [ "$DRY_RUN" -eq 0 ]; then
	printf "\n${RED}Error: No suitable install drives found.${RESET}\n" >&2
	exit 1
fi

if [ -n "$TARGET_DISK_ARG" ]; then
	TARGET_DISK="$TARGET_DISK_ARG"
elif [ "$total_disks" -gt 0 ]; then
	printf "\n${WHITE}Select target drive [1-%d, or type path] (default: 1): ${RESET}" "$total_disks"
	read -r DRIVE_CHOICE || DRIVE_CHOICE="1"
	[ -z "$DRIVE_CHOICE" ] && DRIVE_CHOICE="1"

	case "$DRIVE_CHOICE" in
		[0-9]*)
			if [ "$DRIVE_CHOICE" -ge 1 ] 2>/dev/null && [ "$DRIVE_CHOICE" -le "$total_disks" ] 2>/dev/null; then
				TARGET_DISK=$(sed -n "${DRIVE_CHOICE}p" "$DISKS_FILE")
			else
				TARGET_DISK="$DRIVE_CHOICE"
			fi
			;;
		*)
			TARGET_DISK="$DRIVE_CHOICE"
			;;
	esac
else
	TARGET_DISK="/dev/sda"
fi

if [ ! -b "$TARGET_DISK" ] && [ "$DRY_RUN" -eq 0 ]; then
	printf "${RED}Error: %s is not a valid block device.${RESET}\n" "$TARGET_DISK" >&2
	exit 1
fi

if [ -n "$LIVE_DISK" ] && [ "$TARGET_DISK" = "$LIVE_DISK" ]; then
	printf "${RED}Error: %s is the USB drive Toren is running from; choose the drive to install on.${RESET}\n" "$TARGET_DISK" >&2
	exit 1
fi

printf "${GREEN}✓ Selected drive:${RESET} ${BOLD}%s${RESET}\n\n" "$TARGET_DISK"

# ── STEP 2: Filesystem Selection ───────────────────────────────────────────
printf "${WHITE}╭──────────────────────────────────────────────────────────────╮
│  ${BOLD}[ STEP 2/5 ]  Select Root Filesystem${RESET}${WHITE}                        │
╰──────────────────────────────────────────────────────────────╯${RESET}\n"
printf "  ${WHITE}[1]${RESET} ${BOLD}Btrfs${RESET} ${DIM}(Recommended: subvolumes @, @home, @snapshots, zstd:1 compression)${RESET}\n"
printf "  ${WHITE}[2]${RESET} ${BOLD}ext4${RESET}  ${DIM}(Standard Linux journaling filesystem)${RESET}\n\n"

if [ -n "$CFG_FS" ]; then
	case "$CFG_FS" in
		ext4) FS_CHOICE="2" ;;
		*) FS_CHOICE="1" ;;
	esac
	printf "Filesystem (unattended): %s\n" "$([ "$FS_CHOICE" = "2" ] && echo "ext4" || echo "btrfs")"
else
	printf "${WHITE}Choose filesystem [1/2] (default: 1): ${RESET}"
	read -r FS_CHOICE || FS_CHOICE="1"
	[ -z "$FS_CHOICE" ] && FS_CHOICE="1"
fi

# ── STEP 3: Disk Encryption (LUKS2) ─────────────────────────────────────────
printf "\n${WHITE}╭──────────────────────────────────────────────────────────────╮
│  ${BOLD}[ STEP 3/5 ]  Full-Disk Encryption (LUKS2)${RESET}${WHITE}                    │
╰──────────────────────────────────────────────────────────────╯${RESET}\n"

if [ "$REINSTALL" -eq 1 ]; then
	# Not a choice here: the old system is encrypted, or it is not
	ENCRYPT_ARG=0
	[ "$(blkid -p -s TYPE -o value "$TOREN_PART" 2>/dev/null)" != crypto_LUKS ] || ENCRYPT_ARG=1
fi
if [ "$ENCRYPT_ARG" = "1" ]; then
	ENCRYPT_DISK=1
elif [ "$ENCRYPT_ARG" = "0" ]; then
	ENCRYPT_DISK=0
else
	printf "Encrypt the disk? [Y/n] (default: Y): "
	read -r ENCRYPT_INPUT || ENCRYPT_INPUT="Y"
	[ -z "$ENCRYPT_INPUT" ] && ENCRYPT_INPUT="Y"
	case "$ENCRYPT_INPUT" in
		[nN]|[nN][oO]) ENCRYPT_DISK=0 ;;
		*) ENCRYPT_DISK=1 ;;
	esac
fi

LUKS_PASS=""
if [ "$ENCRYPT_DISK" -eq 1 ]; then
	if [ -n "${CFG_LUKS_PASS:-}" ]; then
		LUKS_PASS="$CFG_LUKS_PASS"
	elif [ -n "${CFG_LUKS_PASS_FILE:-}" ] && [ -f "$CFG_LUKS_PASS_FILE" ]; then
		LUKS_PASS=$(head -n 1 "$CFG_LUKS_PASS_FILE" | tr -d '\r\n')
	elif [ -n "${TOREN_LUKS_PASSPHRASE_FILE:-}" ] && [ -f "$TOREN_LUKS_PASSPHRASE_FILE" ]; then
		LUKS_PASS=$(head -n 1 "$TOREN_LUKS_PASSPHRASE_FILE" | tr -d '\r\n')
	fi

	if [ -z "$LUKS_PASS" ]; then
		while true; do
			printf "Enter disk encryption passphrase (min 8 characters): "
			stty -echo 2>/dev/null || true
			read -r LUKS_PASS || LUKS_PASS=""
			stty echo 2>/dev/null || true
			printf "\n"
			if [ -z "$LUKS_PASS" ]; then
				if [ "$DRY_RUN" -eq 1 ]; then
					LUKS_PASS="dryrunpassphrase123"
					break
				fi
				printf "${RED}Passphrase cannot be empty. Please enter a valid passphrase.${RESET}\n"
				continue
			fi
			if [ "${#LUKS_PASS}" -lt 8 ]; then
				if [ "$DRY_RUN" -eq 1 ]; then
					LUKS_PASS="dryrunpassphrase123"
					break
				fi
				printf "${RED}Passphrase must be at least 8 characters. Please try again.${RESET}\n"
				continue
			fi
			printf "Confirm disk encryption passphrase: "
			stty -echo 2>/dev/null || true
			read -r LUKS_PASS_CONFIRM || LUKS_PASS_CONFIRM=""
			stty echo 2>/dev/null || true
			printf "\n"
			if [ "$LUKS_PASS" = "$LUKS_PASS_CONFIRM" ]; then
				break
			fi
			printf "${RED}Passphrases do not match. Please try again.${RESET}\n"
		done
	fi

	if ! command -v cryptsetup >/dev/null 2>&1 && [ "$DRY_RUN" -eq 0 ]; then
		printf "${RED}Pre-flight error: required tool 'cryptsetup' missing for disk encryption.${RESET}\n" >&2
		exit 1
	fi
	printf "${GREEN}✓ Disk encryption enabled (LUKS2 with argon2id).${RESET}\n"
else
	printf "${DIM}Disk encryption disabled.${RESET}\n"
fi

# ── STEP 4: Identity & Configuration ───────────────────────────────────────
printf "\n${WHITE}╭──────────────────────────────────────────────────────────────╮
│  ${BOLD}[ STEP 4/5 ]  System Identity & User Setup${RESET}${WHITE}                  │
╰──────────────────────────────────────────────────────────────╯${RESET}\n"

bad_answer() {
	printf "${RED}Error: %s${RESET}\n" "$1" >&2
	exit 1
}
# Names, passwords, time zone and language come from the old system.
[ "$REINSTALL" -eq 0 ] || reinstall_check

if [ -n "$CFG_HOSTNAME" ]; then
	HOSTNAME_INPUT="$CFG_HOSTNAME"
	printf "Hostname (unattended): %s\n" "$HOSTNAME_INPUT"
else
	printf "Enter system hostname [default: toren-os]: "
	read -r HOSTNAME_INPUT || HOSTNAME_INPUT="toren-os"
	[ -z "$HOSTNAME_INPUT" ] && HOSTNAME_INPUT="toren-os"
fi

if [ -n "$CFG_USER" ]; then
	USERNAME_INPUT="$CFG_USER"
	printf "Primary user (unattended): %s\n" "$USERNAME_INPUT"
else
	printf "Enter primary username [default: toren]: "
	read -r USERNAME_INPUT || USERNAME_INPUT="toren"
	[ -z "$USERNAME_INPUT" ] && USERNAME_INPUT="toren"
fi

# Both names are checked here, while nothing has been changed yet.
printf '%s\n' "$HOSTNAME_INPUT" | grep -qE '^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$' ||
	bad_answer "'$HOSTNAME_INPUT' cannot be a computer name: use letters, digits and hyphens."
printf '%s\n' "$USERNAME_INPUT" | grep -qE '^[a-z_][a-z0-9_-]{0,31}$' ||
	bad_answer "'$USERNAME_INPUT' cannot be a user name: use small letters, digits, - and _."
# root, or a name the system uses itself, would give an account that cannot log
# in, or fail when the disk is already erased. An ordinary account is fine.
user_uid=$(awk -F: -v u="$USERNAME_INPUT" '$1 == u { print $3; exit }' /etc/passwd)
if [ -n "$user_uid" ]; then
	{ [ "$user_uid" -ge 1000 ] && [ "$user_uid" -lt 65000 ]; } ||
		bad_answer "the user name '$USERNAME_INPUT' belongs to the system; choose another."
elif grep -q "^$USERNAME_INPUT:" /etc/group; then
	bad_answer "the user name '$USERNAME_INPUT' belongs to the system; choose another."
fi

USER_PASS=""
USER_PASS_HASH=""

if [ -n "$CFG_PASS_HASH" ]; then
	USER_PASS_HASH="$CFG_PASS_HASH"
	printf "Password hash provided (unattended).\n"
elif [ -n "$CFG_PASS" ]; then
	USER_PASS="$CFG_PASS"
	printf "Password provided (unattended).\n"
else
	# Prompt for password for primary user
	while true; do
		printf "Enter password for %s: " "$USERNAME_INPUT"
		stty -echo 2>/dev/null || true
		read -r USER_PASS || USER_PASS=""
		stty echo 2>/dev/null || true
		printf "\n"
		if [ -z "$USER_PASS" ]; then
			if [ "$DRY_RUN" -eq 1 ]; then
				USER_PASS="dryrunpass"
				break
			fi
			printf "${RED}Password cannot be empty. Please enter a valid password.${RESET}\n"
			continue
		fi
		printf "Confirm password for %s: " "$USERNAME_INPUT"
		stty -echo 2>/dev/null || true
		read -r USER_PASS_CONFIRM || USER_PASS_CONFIRM=""
		stty echo 2>/dev/null || true
		printf "\n"
		if [ "$USER_PASS" = "$USER_PASS_CONFIRM" ]; then
			break
		fi
		printf "${RED}Passwords do not match. Please try again.${RESET}\n"
	done
fi

ROOT_PASS=""
if [ -n "$CFG_ROOT_PASS" ]; then
	ROOT_PASS="$CFG_ROOT_PASS"
elif [ "$CFG_LOCK_ROOT" = "yes" ] || [ "$CFG_LOCK_ROOT" = "true" ] || [ -n "$CONFIG_ARG" ]; then
	ROOT_PASS=""
else
	# Root account setup (lock or set password)
	printf "Lock root account (recommended for sudo setups)? [Y/n]: "
	read -r LOCK_ROOT_INPUT || LOCK_ROOT_INPUT="Y"
	[ -z "$LOCK_ROOT_INPUT" ] && LOCK_ROOT_INPUT="Y"

	case "$LOCK_ROOT_INPUT" in
		[nN]|[nN][oO])
			while true; do
				printf "Enter root password: "
				stty -echo 2>/dev/null || true
				read -r ROOT_PASS || ROOT_PASS=""
				stty echo 2>/dev/null || true
				printf "\n"
				if [ -z "$ROOT_PASS" ]; then
					if [ "$DRY_RUN" -eq 1 ]; then
						ROOT_PASS="dryrunroot"
						break
					fi
					printf "${RED}Root password cannot be empty.${RESET}\n"
					continue
				fi
				printf "Confirm root password: "
				stty -echo 2>/dev/null || true
				read -r ROOT_PASS_CONFIRM || ROOT_PASS_CONFIRM=""
				stty echo 2>/dev/null || true
				printf "\n"
				if [ "$ROOT_PASS" = "$ROOT_PASS_CONFIRM" ]; then
					break
				fi
				printf "${RED}Passwords do not match. Please try again.${RESET}\n"
			done
			;;
		*)
			ROOT_PASS=""
			;;
	esac
fi

# Which Linux kernel. The standard one is on the install medium; the newest is
# downloaded at the end, once a complete system is on the disk.
KERNEL_CHOICE=standard
if [ -n "$CONFIG_ARG" ]; then
	case "$CFG_KERNEL" in
		'' | standard | linux) ;;
		newest | linux-mainline) KERNEL_CHOICE=newest ;;
		*) echo "Error: unknown kernel in the answer file: $CFG_KERNEL" >&2; exit 1 ;;
	esac
else
	printf "\nWhich Linux kernel do you want?\n"
	printf "  1) Standard (recommended): long-term support, works without internet\n"
	printf "  2) Newest: for very new hardware, downloads about 170 MB\n"
	printf "Kernel [1]: "
	read -r KERNEL_INPUT || KERNEL_INPUT=1
	[ "$KERNEL_INPUT" != 2 ] || KERNEL_CHOICE=newest
fi
KERNEL_DISPLAY="Standard (long-term support)"
[ "$KERNEL_CHOICE" = standard ] || KERNEL_DISPLAY="Newest (downloaded)"

# Alongside mode safety pre-checks and EFI/free-space discovery
check_alongside_safety() {
	disk="$1"

	# 1. Boot mode must be UEFI
	if [ "$IS_UEFI" -ne 1 ]; then
		printf "${RED}Error: Alongside / dual-boot installation requires UEFI mode.${RESET}\n" >&2
		printf "  Legacy BIOS (MBR) cannot safely share an existing disk without risking bootloader corruption.\n" >&2
		exit 1
	fi

	# 2. Check disk partition table
	ptable=$(parted -s "$disk" print 2>/dev/null | grep -i "^Partition Table:" | awk '{print $3}' || echo "")
	if [ "$ptable" = "msdos" ]; then
		printf "${RED}Error: Target disk %s has an MBR (msdos) partition table.${RESET}\n" "$disk" >&2
		printf "  Alongside installation requires GPT. Convert the disk to GPT or wipe the entire drive.\n" >&2
		exit 1
	fi

	# 3. Scan for BitLocker
	for part in $(lsblk -l -n -o NAME,TYPE "$disk" 2>/dev/null | grep 'part' | awk '{print $1}'); do
		pdev="/dev/$part"
		[ -b "$pdev" ] || continue
		ptype=$(blkid -s TYPE -o value "$pdev" 2>/dev/null || true)
		case "$ptype" in
			*BitLocker*|*bitlocker*)
				printf "${RED}Error: Windows BitLocker encryption detected on %s.${RESET}\n" "$pdev" >&2
				printf "  BitLocker locks partition structures and prevents safe alongside installation.\n" >&2
				printf "  Please boot into Windows, suspend or disable BitLocker, and re-run installer.\n" >&2
				exit 1
				;;
		esac
	done

	# 4. Scan NTFS partitions for Fast Startup / Hibernation
	for part in $(lsblk -l -n -o NAME,TYPE "$disk" 2>/dev/null | grep 'part' | awk '{print $1}'); do
		pdev="/dev/$part"
		[ -b "$pdev" ] || continue
		ptype=$(blkid -s TYPE -o value "$pdev" 2>/dev/null || true)
		if [ "$ptype" = "ntfs" ]; then
			ntfs_check=""
			if command -v ntfsfix >/dev/null 2>&1; then
				ntfs_check=$(ntfsfix -n "$pdev" 2>&1 || true)
			fi
			if echo "$ntfs_check" | grep -qiE "hibernated|dirty|fast startup"; then
				printf "${RED}Error: Windows Fast Startup or Hibernation is active on %s.${RESET}\n" "$pdev" >&2
				printf "  The NTFS filesystem was not cleanly unmounted. Modifying partitions may corrupt data.\n" >&2
				printf "  Please boot into Windows, disable Fast Startup in Power Options, shut down cleanly, and restart.\n" >&2
				exit 1
			fi
		fi
	done

	# 5. Discover existing ESP: by its GPT type, so a FAT data partition is not
	# mistaken for it; the first FAT partition only when no type says so.
	EXISTING_ESP=""
	first_vfat=""
	for part in $(lsblk -l -n -o NAME,TYPE "$disk" 2>/dev/null | grep 'part' | awk '{print $1}'); do
		pdev="/dev/$part"
		[ -b "$pdev" ] || continue
		ptype_guid=$(blkid -p -s PART_ENTRY_TYPE -o value "$pdev" 2>/dev/null | tr 'A-Z' 'a-z' || true)
		if [ "$ptype_guid" = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" ]; then
			EXISTING_ESP="$pdev"
			break
		fi
		btype=$(blkid -s TYPE -o value "$pdev" 2>/dev/null || true)
		[ -z "$first_vfat" ] && [ "$btype" = "vfat" ] && first_vfat="$pdev"
	done
	[ -n "$EXISTING_ESP" ] || EXISTING_ESP="$first_vfat"

	if [ -z "$EXISTING_ESP" ] && [ "$DRY_RUN" -eq 0 ]; then
		printf "${RED}Error: No existing EFI System Partition (ESP) found on %s.${RESET}\n" "$disk" >&2
		printf "  Alongside installation requires an existing ESP to preserve existing OS boot entries.\n" >&2
		exit 1
	fi
	PART_EFI="${EXISTING_ESP:-${disk}p1}"
}

find_unallocated_slice() {
	disk="$1"
	parted -s "$disk" unit MiB print free 2>/dev/null | awk '
	/Free Space/ {
		start = $1; end = $2; sz = $3;
		sub(/MiB/, "", sz);
		sub(/MiB/, "", start);
		sub(/MiB/, "", end);
		s = int(start); if (start > s) s = s + 1;
		e = int(end);
		if (e - s > max_sz) {
			max_sz = e - s;
			best_start = s;
			best_end = e;
		}
	}
	END {
		# 2 MiB may be lost to rounding when exactly 20 GiB was freed
		if (max_sz >= 20478) {
			print best_start, best_end, max_sz;
		}
	}'
}

if [ "$DUAL_BOOT" -eq 1 ] && [ "$DRY_RUN" -eq 0 ]; then
	check_alongside_safety "$TARGET_DISK"
fi

# ── Making room: shrink one partition so the freed space holds Toren ─────────
# Checked here, before anything is confirmed; done at the partitioning step.
# The installer works the numbers out again rather than trusting the answer
# file: the new size must leave the partition's data plus headroom, and free
# at least 20 GiB.
check_shrink_plan() {
	[ -n "$SHRINK_PART" ] || return 0
	fail_shrink() {
		printf "${RED}Error: cannot shrink %s: %s${RESET}\n" "$SHRINK_PART" "$1" >&2
		exit 1
	}
	[ "$DUAL_BOOT" -eq 1 ] || fail_shrink "shrinking is only for installing alongside another system"
	[ -b "$SHRINK_PART" ] || fail_shrink "no such partition"
	case "$SHRINK_TO_MB" in '' | *[!0-9]*) fail_shrink "shrink_to_mb must be a whole number of MiB" ;; esac
	shrink_name=${SHRINK_PART##*/}
	[ "$(lsblk -no PKNAME "$SHRINK_PART" 2>/dev/null | head -n1)" = "${TARGET_DISK##*/}" ] \
		|| [ -e "/sys/class/block/${TARGET_DISK##*/}/$shrink_name" ] \
		|| fail_shrink "it is not on $TARGET_DISK"
	[ -z "$(lsblk -no MOUNTPOINTS "$SHRINK_PART" 2>/dev/null | tr -d '[:space:]')" ] || fail_shrink "it is mounted"
	SHRINK_NUM=$(cat "/sys/class/block/$shrink_name/partition" 2>/dev/null || echo "")
	[ -n "$SHRINK_NUM" ] || fail_shrink "cannot read its partition number"
	shrink_cur_mb=$(($(cat "/sys/class/block/$shrink_name/size") * 512 / 1048576))
	SHRINK_FS=$(blkid -s TYPE -o value "$SHRINK_PART" 2>/dev/null || true)
	shrink_min_mb=$(fs_min_mb "$SHRINK_PART") || fail_shrink "its filesystem cannot be shrunk"
	shrink_keep_mb=$((shrink_min_mb + $(shrink_headroom_mb "$shrink_min_mb")))
	[ "$SHRINK_TO_MB" -ge "$shrink_keep_mb" ] || fail_shrink "it must stay at least ${shrink_keep_mb} MiB to keep its data and some room"
	[ $((shrink_cur_mb - SHRINK_TO_MB)) -ge 20480 ] || fail_shrink "that frees less than the 20 GiB Toren needs"
}

# Shrinks the filesystem, then the partition, and checks the partition really
# changed. NTFS is shrunk to the new partition size exactly, as GParted does:
# ntfsresize marks the volume for a check afterwards (Windows runs chkdsk once
# at its next start), and that mark stops any second resize. ext4 is shrunk a
# little below the target and grown to fill the partition. If the partition
# step fails, the filesystem is grown back, so the disk is left as it was.
shrink_partition() {
	part="$SHRINK_PART"
	name=${part##*/}
	start_s=$(cat "/sys/class/block/$name/start")
	new_s=$((SHRINK_TO_MB * 2048))
	end_s=$((start_s + new_s - 1))
	fs_bytes=$((SHRINK_TO_MB * 1048576))
	[ "$SHRINK_FS" = ext4 ] && fs_bytes=$(((SHRINK_TO_MB - 16) * 1048576))
	printf "  Shrinking %s (%s) to %s MiB to make room...\n" "$part" "$SHRINK_FS" "$SHRINK_TO_MB"

	case "$SHRINK_FS" in
		ntfs)
			ntfsresize --no-action --no-progress-bar --size "$fs_bytes" "$part" >/dev/null \
				|| { echo "ERROR: ntfsresize refused the new size (nothing was changed)" >&2; exit 1; }
			printf 'y\n' | ntfsresize --no-progress-bar --size "$fs_bytes" "$part" >/dev/null \
				|| { echo "ERROR: ntfsresize failed while shrinking $part" >&2; exit 1; }
			;;
		ext4)
			rc=0; e2fsck -f -y "$part" >/dev/null 2>&1 || rc=$?
			[ "$rc" -lt 4 ] || { echo "ERROR: e2fsck found errors on $part it could not fix (nothing was changed)" >&2; exit 1; }
			resize2fs "$part" "$((fs_bytes / 1024))K" >/dev/null 2>&1 \
				|| { echo "ERROR: resize2fs failed while shrinking $part" >&2; exit 1; }
			;;
	esac

	grow_back() {
		case "$SHRINK_FS" in
			ntfs) printf 'y\n' | ntfsresize --force --no-progress-bar "$part" >/dev/null 2>&1 || true ;;
			ext4) resize2fs "$part" >/dev/null 2>&1 || true ;;
		esac
	}

	printf 'Yes\n' | parted ---pretend-input-tty "$TARGET_DISK" unit s resizepart "$SHRINK_NUM" "${end_s}s" >/dev/null 2>&1 || true
	partx -u "$TARGET_DISK" 2>/dev/null || true
	command -v udevadm >/dev/null 2>&1 && udevadm settle --timeout=10 2>/dev/null || true
	got_s=$(cat "/sys/class/block/$name/size" 2>/dev/null || echo 0)
	if [ "$got_s" -ne "$new_s" ]; then
		echo "ERROR: the partition table did not take the new size of $part; growing its filesystem back" >&2
		grow_back
		exit 1
	fi
	# ext4 was left 16 MiB short: fill the partition exactly.
	[ "$SHRINK_FS" = ext4 ] && grow_back
	printf "  %s now %s MiB.\n" "$part" "$SHRINK_TO_MB"
}

if [ "$DRY_RUN" -eq 0 ]; then
	check_shrink_plan
fi

# Erasing: the disk must hold Toren and must not be the one this system runs
# from. Said here, not after the disk is empty.
check_wipe_target() {
	need_gb=11
	[ "$FS_CHOICE" = "2" ] && need_gb=20
	disk_mb=$(($(cat "/sys/class/block/${TARGET_DISK##*/}/size" 2>/dev/null || echo 0) / 2048))
	[ "$disk_mb" -ge $((need_gb * 1024)) ] ||
		bad_answer "$TARGET_DISK is too small: Toren needs at least $need_gb GiB."
	if lsblk -lno MOUNTPOINTS "$TARGET_DISK" 2>/dev/null | grep -qx '/'; then
		bad_answer "this system is running from $TARGET_DISK; choose another drive."
	fi
}
if [ "$DUAL_BOOT" -eq 0 ] && [ "$REINSTALL" -eq 0 ] && [ "$DRY_RUN" -eq 0 ]; then
	check_wipe_target
fi

# The other systems on the target disk, found from the live system (where
# os-prober sees every partition) before anything changes. After GRUB is set
# up, any Windows it missed from inside the chroot is added by hand.
OTHER_OSES=""
if [ $((DUAL_BOOT + REINSTALL)) -ge 1 ] && command -v os-prober >/dev/null 2>&1; then
	OTHER_OSES=$(os-prober 2>/dev/null | while IFS= read -r line; do
		pdev=${line%%:*}
		pdev=${pdev%%@*}
		[ "$(lsblk -no PKNAME "$pdev" 2>/dev/null | head -n1)" = "${TARGET_DISK##*/}" ] && printf '%s\n' "$line"
	done || true)
fi

# A second system beside this Toren: keep it in the boot menu.
if [ "$REINSTALL" -eq 1 ] && printf '%s\n' "$OTHER_OSES" | grep -v '^$' | grep -qviE ':(Toren|Void)[^:]*:'; then
	DUAL_BOOT=1
fi

# ── STEP 5: Review & Final Confirmation ────────────────────────────────────
FS_DISPLAY="Btrfs (subvolumes @, @home, @snapshots, compress=zstd:1)"
[ "$FS_CHOICE" = "2" ] && FS_DISPLAY="ext4 (defaults, noatime)"

BOOT_DISPLAY="GRUB EFI (UEFI 64-bit)"
[ "$IS_UEFI" -eq 0 ] && BOOT_DISPLAY="GRUB MBR (Legacy BIOS)"

ENCRYPT_DISPLAY="None"
[ "$ENCRYPT_DISK" -eq 1 ] && ENCRYPT_DISPLAY="LUKS2 (argon2id)"

ROOT_STATUS="Locked (sudo only via wheel group)"
[ -n "$ROOT_PASS" ] && ROOT_STATUS="Password set"

INSTALL_MODE_DISPLAY="Clean Install (Wipe entire disk)"
[ "$DUAL_BOOT" -eq 1 ] && INSTALL_MODE_DISPLAY="Install Alongside (Preserve existing OS & partition table)"
[ "$REINSTALL" -eq 1 ] && INSTALL_MODE_DISPLAY="Reinstall on $TOREN_PART (keep all files in /home)"

printf "\n${WHITE}╭──────────────────────────────────────────────────────────────╮
│                   INSTALLATION SPECIFICATION                 │
├──────────────────────────────────────────────────────────────┤${RESET}\n"
printf "${WHITE}│${RESET} Target Disk:    ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "$TARGET_DISK"
printf "${WHITE}│${RESET} Install Mode:   ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "$INSTALL_MODE_DISPLAY"
printf "${WHITE}│${RESET} Bootloader:     ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "$BOOT_DISPLAY"
printf "${WHITE}│${RESET} Encryption:     ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "$ENCRYPT_DISPLAY"
printf "${WHITE}│${RESET} Filesystem:     ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "$FS_DISPLAY"
printf "${WHITE}│${RESET} Linux kernel:   ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "$KERNEL_DISPLAY"
printf "${WHITE}│${RESET} Hostname:       ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "$HOSTNAME_INPUT"
printf "${WHITE}│${RESET} User Account:   ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "$USERNAME_INPUT (wheel, toren-hw)"
printf "${WHITE}│${RESET} Root Account:   ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "$ROOT_STATUS"
if [ -n "$SHRINK_PART" ]; then
	printf "${WHITE}│${RESET} Make room:      ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "shrink $SHRINK_PART to $SHRINK_TO_MB MiB"
fi
if [ "$DUAL_BOOT" -eq 1 ]; then
	if [ -n "$OTHER_OSES" ]; then
		printf '%s\n' "$OTHER_OSES" | while IFS= read -r line; do
			rest=${line#*:}
			printf "${WHITE}│${RESET} Boot menu adds: ${BOLD}%-44.44s${RESET}${WHITE}│${RESET}\n" "${rest%%:*}"
		done
	else
		printf "${WHITE}│${RESET} Other systems:  ${BOLD}%-44s${RESET} ${WHITE}│${RESET}\n" "none found on this disk"
	fi
fi
printf "${WHITE}╰──────────────────────────────────────────────────────────────╯${RESET}\n\n"

if [ "$DRY_RUN" -eq 1 ]; then
	printf "${YELLOW}${BOLD}DRY RUN SUMMARY:${RESET}\n"
	if [ "$REINSTALL" -eq 1 ]; then
		printf "  1. Build the new system beside the old one on %s, with /home not mounted\n" "$TOREN_PART"
		printf "  2. Recreate the accounts with their numbers and passwords, and attach /home\n"
		printf "  3. Exchange the two systems; keep the old one as @before-reinstall-<time>\n"
		printf "  4. Never touch the partition table, format, or erase\n\n"
	elif [ "$DUAL_BOOT" -eq 1 ]; then
		printf "  1. Install Alongside: preserve existing partition table and other operating systems\n"
		printf "  2. Pre-flight verification: UEFI verified, BitLocker inactive, NTFS clean, ESP preserved at %s\n" "${PART_EFI:-${TARGET_DISK}p1}"
		printf "  3. Allocate partition(s) into contiguous unallocated free space on %s\n" "$TARGET_DISK"
		if [ "$ENCRYPT_DISK" -eq 1 ]; then
			printf "     Format unencrypted /boot partition and root partition with LUKS2 (argon2id, label TOREN_CRYPT)\n"
			printf "     Open LUKS container as /dev/mapper/toren_root\n"
		fi
		printf "  4. Format root filesystem with %s (never wipe disk or existing partitions)\n" "$FS_DISPLAY"
		if [ "$FS_CHOICE" != "2" ]; then
			printf "     Create Btrfs subvolumes: @ -> /, @home -> /home, @snapshots -> /.snapshots\n"
		fi
		printf "  5. Deploy rootfs via rsync to /mnt/toren-target\n"
		printf "  6. Configure fstab with persistent UUIDs, preserve ESP without formatting\n"
		printf "  7. Set credentials: user '%s' password, root: %s\n" "$USERNAME_INPUT" "$ROOT_STATUS"
		printf "  8. Configure GRUB with os-prober enabled (GRUB_DISABLE_OS_PROBER=false) to detect existing OS\n"
		printf "  9. Install GRUB EFI to EFI/Toren without overwriting fallback EFI/BOOT/BOOTX64.EFI\n\n"
	elif [ "$ENCRYPT_DISK" -eq 1 ]; then
		if [ "$IS_UEFI" -eq 1 ]; then
			printf "  1. Partition %s (GPT: 512MB ESP, 1GB unencrypted /boot, LUKS2 root)\n" "$TARGET_DISK"
		else
			printf "  1. Partition %s (MBR: 1GB unencrypted /boot with boot flag, LUKS2 root)\n" "$TARGET_DISK"
		fi
		printf "  2. Format root partition with LUKS2 (argon2id, label TOREN_CRYPT)\n"
		printf "  3. Open LUKS container as /dev/mapper/toren_root\n"
		printf "  4. Format /boot with ext4 and /dev/mapper/toren_root with %s\n" "$FS_DISPLAY"
		if [ "$FS_CHOICE" != "2" ]; then
			printf "     Create Btrfs subvolumes: @ -> /, @home -> /home, @snapshots -> /.snapshots\n"
		fi
		printf "  5. Deploy rootfs via rsync to /mnt/toren-target\n"
		printf "  6. Configure /etc/crypttab, dracut crypt module, fstab with persistent UUIDs, and GRUB rd.luks.uuid\n"
		printf "  7. Set credentials: user '%s' password, root: %s\n" "$USERNAME_INPUT" "$ROOT_STATUS"
		printf "  8. Remove live-only configs (agetty autologin, NOPASSWD, live session files)\n"
		printf "  9. Run post-installation verification check (verifying /etc/crypttab and initramfs crypt support).\n\n"
	else
		printf "  1. Partition %s (GPT for UEFI with 512MB ESP, or MBR for BIOS)\n" "$TARGET_DISK"
		printf "  2. Format with %s\n" "$FS_DISPLAY"
		if [ "$FS_CHOICE" != "2" ]; then
			printf "     Create Btrfs subvolumes: @ -> /, @home -> /home, @snapshots -> /.snapshots\n"
		fi
		printf "  3. Deploy rootfs via rsync to /mnt/toren-target\n"
		printf "  4. Configure fstab with persistent UUIDs, regenerate initramfs, install GRUB\n"
		printf "  5. Set credentials: user '%s' password, root: %s\n" "$USERNAME_INPUT" "$ROOT_STATUS"
		printf "  6. Remove live-only configs (agetty autologin, NOPASSWD, live session files)\n"
		printf "  7. Run post-installation verification check.\n\n"
	fi
	printf "${GREEN}Dry-run completed successfully.${RESET}\n"
	exit 0
fi

if [ -z "$CONFIG_ARG" ]; then
	if [ "$DUAL_BOOT" -eq 1 ]; then
		printf "${YELLOW}${BOLD}⚠  Dual-Boot Confirmation: Installing alongside existing operating systems on %s.${RESET}\n" "$TARGET_DISK"
		printf "${WHITE}Type ${BOLD}'YES'${RESET}${WHITE} to partition free space and install Toren Linux: ${RESET}"
	else
		printf "${RED}${BOLD}⚠  CRITICAL WARNING: ALL EXISTING DATA ON %s WILL BE ERASED!${RESET}\n" "$TARGET_DISK"
		printf "${WHITE}Type ${BOLD}'YES'${RESET}${WHITE} to format disk and install Toren Linux: ${RESET}"
	fi
	read -r CONFIRM
	if [ "$CONFIRM" != "YES" ]; then
		printf "\n${DIM}Installation cancelled by user.${RESET}\n"
		exit 0
	fi
fi

# ── EXECUTION: Partitioning, Formatting, Deployment ────────────────────────
# How long each step took, printed after it, so a slow install shows where.
INSTALL_T0=$(date +%s)
STEP_T0=$INSTALL_T0
step_done() {
	now=$(date +%s)
	printf "${DIM}  took %s s${RESET}\n" "$((now - STEP_T0))"
	STEP_T0=$now
}

# The live session has been reading and checking the system image since it
# started. Finish that first: nothing is erased for an image that is damaged,
# and the copy then comes from memory. Copying while the stick is still being
# read would make it jump around, which is many times slower.
if [ -x /usr/share/toren/session/toren-live-preload ] &&
	! /usr/share/toren/session/toren-live-preload --check; then
	printf "\n${RED}${BOLD}The install medium is damaged. Nothing on %s was changed.${RESET}\n" "$TARGET_DISK" >&2
	printf "Write the ISO to the USB stick again, or use another stick, and try once more.\n" >&2
	exit 1
fi
step_done
printf "\n${WHITE}${BOLD}[1/5] Partitioning target disk (%s)...${RESET}\n" "$TARGET_DISK"

if [ "$REINSTALL" -eq 1 ]; then
	printf "  Reinstalling: the partitions stay as they are.\n"
elif [ "$DUAL_BOOT" -eq 1 ]; then
	# Alongside mode: Never wipefs, never mklabel!
	if [ -n "$SHRINK_PART" ]; then
		shrink_partition
	fi
	slice_info=$(find_unallocated_slice "$TARGET_DISK" || echo "")
	slice_start=$(echo "$slice_info" | awk '{print $1}')
	slice_end=$(echo "$slice_info" | awk '{print $2}')
	if [ -z "$slice_start" ] || [ -z "$slice_end" ]; then
		echo "ERROR: Could not find contiguous unallocated free space (>= 20GB) on $TARGET_DISK" >&2
		exit 1
	fi

	# The partition parted just made: the one not there before. parted takes the
	# lowest free number, so "the last one listed" can be another system's.
	disk_parts() { lsblk -l -n -o NAME,TYPE "$TARGET_DISK" 2>/dev/null | awk '$2 == "part" {print $1}' | sort; }
	new_part() {
		partx -u "$TARGET_DISK" 2>/dev/null || true
		command -v udevadm >/dev/null 2>&1 && udevadm settle --timeout=10 2>/dev/null || true
		disk_parts >"/tmp/toren-parts-after.$$"
		name=$(comm -13 "/tmp/toren-parts-before.$$" "/tmp/toren-parts-after.$$" | head -n1)
		cp "/tmp/toren-parts-after.$$" "/tmp/toren-parts-before.$$"
		[ -n "$name" ] || { echo "ERROR: could not find the partition just created on $TARGET_DISK" >&2; exit 1; }
		echo "/dev/$name"
	}
	disk_parts >"/tmp/toren-parts-before.$$"
	if [ "$ENCRYPT_DISK" -eq 1 ]; then
		boot_end=$((slice_start + 1024))
		parted -s "$TARGET_DISK" mkpart "TOREN_BOOT" ext4 "${slice_start}MiB" "${boot_end}MiB"
		PART_BOOT=$(new_part)
		parted -s "$TARGET_DISK" mkpart "TorenRoot" "${boot_end}MiB" "${slice_end}MiB"
		PART_ROOT_RAW=$(new_part)
	else
		parted -s "$TARGET_DISK" mkpart "TorenRoot" "${slice_start}MiB" "${slice_end}MiB"
		PART_ROOT_RAW=$(new_part)
		PART_BOOT=""
	fi
	rm -f "/tmp/toren-parts-before.$$" "/tmp/toren-parts-after.$$"
else
	# Clean install: wipe entire disk. Something on it may be open, such as a
	# partition the file manager mounted; that would stop the wipe half-way.
	lsblk -lnpo NAME "$TARGET_DISK" | while IFS= read -r used; do
		swapoff "$used" 2>/dev/null || true
		umount -A "$used" 2>/dev/null || true
	done
	wipefs -a "$TARGET_DISK"

	if [ "$ENCRYPT_DISK" -eq 1 ]; then
		if [ "$IS_UEFI" -eq 1 ]; then
			parted -s "$TARGET_DISK" mklabel gpt
			parted -s "$TARGET_DISK" mkpart "ESP" fat32 1MiB 513MiB
			parted -s "$TARGET_DISK" set 1 esp on
			parted -s "$TARGET_DISK" mkpart "TOREN_BOOT" ext4 513MiB 1537MiB
			parted -s "$TARGET_DISK" mkpart "TorenRoot" 1537MiB 100%
		else
			parted -s "$TARGET_DISK" mklabel msdos
			parted -s "$TARGET_DISK" mkpart primary ext4 1MiB 1025MiB
			parted -s "$TARGET_DISK" set 1 boot on
			parted -s "$TARGET_DISK" mkpart primary 1025MiB 100%
		fi
	else
		if [ "$IS_UEFI" -eq 1 ]; then
			parted -s "$TARGET_DISK" mklabel gpt
			parted -s "$TARGET_DISK" mkpart "ESP" fat32 1MiB 513MiB
			parted -s "$TARGET_DISK" set 1 esp on
			parted -s "$TARGET_DISK" mkpart "TorenRoot" 513MiB 100%
		else
			parted -s "$TARGET_DISK" mklabel msdos
			parted -s "$TARGET_DISK" mkpart primary 1MiB 100%
			parted -s "$TARGET_DISK" set 1 boot on
		fi
	fi

	# Wait briefly for kernel/udev partition nodes before resolving names
	command -v udevadm >/dev/null 2>&1 && udevadm settle --timeout=5 2>/dev/null || true
	sleep 1

	# Any disk ending in a digit (nvme0n1, mmcblk0, loop5) uses 'p' before partition number
	case "$TARGET_DISK" in
		*[0-9]) _p="p" ;;
		*)      _p="" ;;
	esac

	# Resolve partition names for clean install
	if [ "$ENCRYPT_DISK" -eq 1 ]; then
		if [ "$IS_UEFI" -eq 1 ]; then
			PART_EFI="${TARGET_DISK}${_p}1"
			PART_BOOT="${TARGET_DISK}${_p}2"
			PART_ROOT_RAW="${TARGET_DISK}${_p}3"
		else
			PART_BOOT="${TARGET_DISK}${_p}1"
			PART_ROOT_RAW="${TARGET_DISK}${_p}2"
			PART_EFI=""
		fi
	else
		if [ "$IS_UEFI" -eq 1 ]; then
			PART_EFI="${TARGET_DISK}${_p}1"
			PART_ROOT_RAW="${TARGET_DISK}${_p}2"
		else
			PART_ROOT_RAW="${TARGET_DISK}${_p}1"
			PART_EFI=""
		fi
		PART_BOOT=""
	fi
fi
printf "${GREEN}✓ Partition table generated.${RESET}\n"

step_done
printf "${WHITE}${BOLD}[2/5] Formatting filesystems...${RESET}\n"
if [ "$IS_UEFI" -eq 1 ] && [ "$REINSTALL" -eq 0 ]; then
	if [ "$DUAL_BOOT" -eq 1 ]; then
		printf "  Dual-boot mode: preserving existing ESP at %s\n" "$PART_EFI"
	else
		mkfs.vfat -F 32 -n "TOREN_ESP" "$PART_EFI"
	fi
fi

if [ "$REINSTALL" -eq 1 ]; then
	printf "  Nothing is formatted.\n"
elif [ "$ENCRYPT_DISK" -eq 1 ]; then
	printf "  Formatting separate /boot partition (%s) with ext4...\n" "$PART_BOOT"
	mkfs.ext4 -F -L "TOREN_BOOT" "$PART_BOOT"

	printf "  Encrypting root partition (%s) with LUKS2 (argon2id)...\n" "$PART_ROOT_RAW"
	printf '%s' "$LUKS_PASS" | cryptsetup luksFormat --type luks2 --pbkdf argon2id --label TOREN_CRYPT --batch-mode --key-file=- "$PART_ROOT_RAW"
	printf '%s' "$LUKS_PASS" | cryptsetup open --key-file=- "$PART_ROOT_RAW" toren_root
	PART_ROOT_FS="/dev/mapper/toren_root"
else
	PART_ROOT_FS="$PART_ROOT_RAW"
fi

mkdir -p "$TARGET_DIR"

# The live system itself, as one Btrfs image (installation/image-write). Set
# TOREN_INSTALL_COPY=1 to copy file by file instead.
ROOTFS_BTRFS_IMAGE="/run/initramfs/live/LiveOS/squashfs.img"
ROOTFS_BTRFS_FAST=0

mount_btrfs_subvolumes() {
	mount -t btrfs -o "$BTRFS_BASE_OPTS,subvol=@" "$PART_ROOT_FS" "$TARGET_DIR"
	mkdir -p "$TARGET_DIR/home" "$TARGET_DIR/.snapshots"
	mount -t btrfs -o "$BTRFS_BASE_OPTS,subvol=@home" "$PART_ROOT_FS" "$TARGET_DIR/home"
	mount -t btrfs -o "$BTRFS_BASE_OPTS,subvol=@snapshots" "$PART_ROOT_FS" "$TARGET_DIR/.snapshots"
}

format_btrfs_target() {
	printf "  Formatting root with Btrfs and creating subvolumes (@, @home, @snapshots)...\n"
	mkfs.btrfs -f -L "TOREN_ROOT" "$PART_ROOT_FS"

	TMP_BTRFS="/mnt/toren-subvols.$$"
	mkdir -p "$TMP_BTRFS"
	mount -t btrfs "$PART_ROOT_FS" "$TMP_BTRFS"
	btrfs subvolume create "$TMP_BTRFS/@"
	btrfs subvolume create "$TMP_BTRFS/@home"
	btrfs subvolume create "$TMP_BTRFS/@snapshots"
	umount "$TMP_BTRFS"
	rmdir "$TMP_BTRFS"

	mount_btrfs_subvolumes
}

mount_boot_and_efi() {
	if [ "$ENCRYPT_DISK" -eq 1 ]; then
		mkdir -p "$TARGET_DIR/boot"
		mount "$PART_BOOT" "$TARGET_DIR/boot"
	fi
	if [ "$IS_UEFI" -eq 1 ]; then
		mkdir -p "$TARGET_DIR/boot/efi"
		mount "$PART_EFI" "$TARGET_DIR/boot/efi"
	fi
}

if [ "$REINSTALL" -eq 1 ]; then
	reinstall_begin
elif [ "$FS_CHOICE" != "2" ] && [ "${TOREN_INSTALL_COPY:-0}" != 1 ] && [ -r "$ROOTFS_BTRFS_IMAGE" ] &&
	command -v toren-image-write >/dev/null 2>&1 && command -v btrfstune >/dev/null 2>&1; then
	FS_TYPE="btrfs"
	BTRFS_BASE_OPTS="defaults,noatime,compress=zstd:1"
	ROOTFS_BTRFS_FAST=1
	printf "  Root arrives formatted, with the system image.\n"
elif [ "$FS_CHOICE" != "2" ] && command -v mkfs.btrfs >/dev/null 2>&1; then
	FS_TYPE="btrfs"
	BTRFS_BASE_OPTS="defaults,noatime,compress=zstd:1"
	format_btrfs_target
	mount_boot_and_efi
else
	printf "  Formatting root with ext4...\n"
	mkfs.ext4 -F -L "TOREN_ROOT" "$PART_ROOT_FS"
	FS_TYPE="ext4"
	mount -t ext4 -o defaults,noatime "$PART_ROOT_FS" "$TARGET_DIR"
	mount_boot_and_efi
fi
printf "${GREEN}✓ Filesystems ready.${RESET}\n"

step_done
printf "${WHITE}${BOLD}[3/5] Deploying Toren Linux system image (rootfs)...${RESET}\n"
deploy_rootfs_btrfs_image() {
	[ "$ROOTFS_BTRFS_FAST" -eq 1 ] || return 1
	printf "  Writing the system image to %s...\n" "$PART_ROOT_FS"
	wipefs -a "$PART_ROOT_FS" >/dev/null 2>&1 || true
	# It checks every block, and skips those that hold nothing.
	toren-image-write write-squashfs "$ROOTFS_BTRFS_IMAGE" "$PART_ROOT_FS" || return 1
	# Every installed system needs an ID of its own, before it is mounted: the
	# live system runs from a file system with the same one.
	btrfstune -f -u "$PART_ROOT_FS" >/dev/null || return 1

	TMP_BTRFS="/mnt/toren-image.$$"
	mkdir -p "$TMP_BTRFS"
	mount -t btrfs -o subvolid=5 "$PART_ROOT_FS" "$TMP_BTRFS" || { rmdir "$TMP_BTRFS" 2>/dev/null || true; return 1; }
	# The live system boots from @ as the default subvolume. An installed one
	# names it in fstab, and a rollback could not replace a default.
	if ! { [ -d "$TMP_BTRFS/@/usr" ] &&
		btrfs filesystem resize max "$TMP_BTRFS" >/dev/null &&
		btrfs subvolume set-default 5 "$TMP_BTRFS" &&
		btrfs subvolume create "$TMP_BTRFS/@home" >/dev/null &&
		btrfs subvolume create "$TMP_BTRFS/@snapshots" >/dev/null &&
		{ [ ! -d "$TMP_BTRFS/@/home" ] || cp -a "$TMP_BTRFS/@/home/." "$TMP_BTRFS/@home/"; } &&
		rm -rf "$TMP_BTRFS/@/home" && mkdir -m 0755 "$TMP_BTRFS/@/home"; }; then
		umount "$TMP_BTRFS" 2>/dev/null || true
		rmdir "$TMP_BTRFS" 2>/dev/null || true
		return 1
	fi
	umount "$TMP_BTRFS" || return 1
	rmdir "$TMP_BTRFS" 2>/dev/null || true

	mount_btrfs_subvolumes || return 1
	mkdir -p "$TARGET_DIR/dev" "$TARGET_DIR/proc" "$TARGET_DIR/sys" \
		"$TARGET_DIR/tmp" "$TARGET_DIR/run" "$TARGET_DIR/mnt" "$TARGET_DIR/media"
	chmod 1777 "$TARGET_DIR/tmp"

	if [ "$ENCRYPT_DISK" -eq 1 ] && [ -d "$TARGET_DIR/boot" ]; then
		BOOT_TMP="/mnt/toren-boot.$$"
		mkdir -p "$BOOT_TMP"
		mount "$PART_BOOT" "$BOOT_TMP" || { rmdir "$BOOT_TMP" 2>/dev/null || true; return 1; }
		cp -a "$TARGET_DIR/boot/." "$BOOT_TMP/" || { umount "$BOOT_TMP" 2>/dev/null || true; rmdir "$BOOT_TMP" 2>/dev/null || true; return 1; }
		umount "$BOOT_TMP"
		rmdir "$BOOT_TMP" 2>/dev/null || true
		rm -rf "$TARGET_DIR/boot"/*
	fi
	mount_boot_and_efi || return 1

	# The image is the system as it was built. What was set up in the live
	# session and is wanted later: the networks and paired devices.
	for kept in etc/NetworkManager/system-connections var/lib/bluetooth; do
		[ -d "/$kept" ] || continue
		mkdir -p "$TARGET_DIR/$kept"
		cp -a "/$kept/." "$TARGET_DIR/$kept/" || return 1
	done
}

deploy_rootfs_fast() {
	mkdir -p \
		"$TARGET_DIR/dev" "$TARGET_DIR/proc" "$TARGET_DIR/sys" \
		"$TARGET_DIR/tmp" "$TARGET_DIR/run" "$TARGET_DIR/mnt" \
		"$TARGET_DIR/media" "$TARGET_DIR/var/cache" \
		"$TARGET_DIR/boot" "$TARGET_DIR/usr"
	chmod 1777 "$TARGET_DIR/tmp"

	if command -v tar >/dev/null 2>&1; then
		printf "  Deploying rootfs via sequential stream...\n"
		tar_xattrs=""
		# The live session's own home folders have no place among the kept ones
		no_home=""
		[ "$REINSTALL" -eq 0 ] || no_home="--exclude=./home/* --exclude=./.snapshots/*"
		if tar --help 2>/dev/null | grep -q -- '--xattrs'; then
			tar_xattrs="--xattrs --xattrs-include=security.capability"
		fi
		# Stream linearly from the squashfs so USB flash sticks do not contend
		# across competing readers.
		# shellcheck disable=SC2086
		if tar -C / --one-file-system $tar_xattrs \
			--exclude='./dev/*' \
			--exclude='./proc/*' \
			--exclude='./sys/*' \
			--exclude='./tmp/*' \
			--exclude='./run/*' \
			--exclude='./mnt/*' \
			--exclude='./media/*' \
			--exclude='./lost+found' \
			--exclude='./var/cache/*' \
			$no_home \
			-cpf - . | tar -C "$TARGET_DIR" --numeric-owner $tar_xattrs -xpf -; then
			chmod 1777 "$TARGET_DIR/tmp"
			return 0
		fi
	fi

	return 1
}

if ! deploy_rootfs_btrfs_image; then
	if [ "$ROOTFS_BTRFS_FAST" -eq 1 ]; then
		printf "  The system image could not be written; copying the files instead.\n"
		umount "$TARGET_DIR/boot/efi" 2>/dev/null || true
		umount "$TARGET_DIR/boot" 2>/dev/null || true
		umount "$TARGET_DIR/.snapshots" 2>/dev/null || true
		umount "$TARGET_DIR/home" 2>/dev/null || true
		umount "$TARGET_DIR" 2>/dev/null || true
		format_btrfs_target
		mount_boot_and_efi
	fi
	if ! deploy_rootfs_fast; then
		if [ "$REINSTALL" -eq 1 ]; then
			echo "ERROR: the new system could not be copied; the old one was not changed" >&2
			exit 1
		fi
		printf "  Sequential copy fallback to rsync...\n"
		rsync -aW \
			--exclude='/dev/*' \
			--exclude='/proc/*' \
			--exclude='/sys/*' \
			--exclude='/tmp/*' \
			--exclude='/run/*' \
			--exclude='/mnt/*' \
			--exclude='/media/*' \
			--exclude='/lost+found' \
			--exclude='/var/cache/*' \
			/ "$TARGET_DIR/"
	fi
fi
printf "${GREEN}✓ System image copied.${RESET}\n"

step_done
printf "${WHITE}${BOLD}[4/5] Configuring system services, fstab, and identity...${RESET}\n"
ROOT_UUID=$(blkid -s UUID -o value "$PART_ROOT_FS")
if [ -z "$ROOT_UUID" ]; then
	echo "ERROR: Failed to retrieve UUID for $PART_ROOT_FS" >&2
	exit 1
fi

if [ "$ENCRYPT_DISK" -eq 1 ]; then
	BOOT_UUID=$(blkid -s UUID -o value "$PART_BOOT")
	if [ -z "$BOOT_UUID" ]; then
		echo "ERROR: Failed to retrieve UUID for $PART_BOOT" >&2
		exit 1
	fi
	LUKS_UUID=$(blkid -s UUID -o value "$PART_ROOT_RAW")
	if [ -z "$LUKS_UUID" ]; then
		echo "ERROR: Failed to retrieve UUID for $PART_ROOT_RAW" >&2
		exit 1
	fi
	# Match dracut's default /dev/mapper/luks-<UUID> name so runit stage 1
	# cryptsetup and dracut agree on the mapped device name.
	echo "luks-$LUKS_UUID UUID=$LUKS_UUID none luks,discard" > "$TARGET_DIR/etc/crypttab"
	chmod 0600 "$TARGET_DIR/etc/crypttab"

	# Configure dracut crypt module drop-in
	mkdir -p "$TARGET_DIR/etc/dracut.conf.d"
	cat >"$TARGET_DIR/etc/dracut.conf.d/40-toren-crypt.conf" <<'EOF'
add_dracutmodules+=" crypt "
install_items+=" /etc/crypttab "
EOF
fi

if [ "$IS_UEFI" -eq 1 ]; then
	EFI_UUID=$(blkid -s UUID -o value "$PART_EFI")
	if [ -z "$EFI_UUID" ]; then
		echo "ERROR: Failed to retrieve UUID for $PART_EFI" >&2
		exit 1
	fi
	if [ "$FS_TYPE" = "btrfs" ]; then
		cat >"$TARGET_DIR/etc/fstab" <<EOF
# /etc/fstab: static file system information for Toren Linux
UUID=$ROOT_UUID / btrfs defaults,noatime,compress=zstd:1,subvol=@ 0 0
UUID=$ROOT_UUID /home btrfs defaults,noatime,compress=zstd:1,subvol=@home 0 0
UUID=$ROOT_UUID /.snapshots btrfs defaults,noatime,compress=zstd:1,subvol=@snapshots 0 0
EOF
	else
		cat >"$TARGET_DIR/etc/fstab" <<EOF
# /etc/fstab: static file system information for Toren Linux
UUID=$ROOT_UUID / ext4 defaults,noatime 0 1
EOF
	fi
	if [ "$ENCRYPT_DISK" -eq 1 ]; then
		cat >>"$TARGET_DIR/etc/fstab" <<EOF
UUID=$BOOT_UUID /boot ext4 defaults,noatime 0 2
EOF
	fi
	cat >>"$TARGET_DIR/etc/fstab" <<EOF
UUID=$EFI_UUID /boot/efi vfat defaults,noatime,umask=0077 0 2
tmpfs /tmp tmpfs defaults,nosuid,nodev 0 0
EOF
else
	if [ "$FS_TYPE" = "btrfs" ]; then
		cat >"$TARGET_DIR/etc/fstab" <<EOF
# /etc/fstab: static file system information for Toren Linux
UUID=$ROOT_UUID / btrfs defaults,noatime,compress=zstd:1,subvol=@ 0 0
UUID=$ROOT_UUID /home btrfs defaults,noatime,compress=zstd:1,subvol=@home 0 0
UUID=$ROOT_UUID /.snapshots btrfs defaults,noatime,compress=zstd:1,subvol=@snapshots 0 0
EOF
	else
		cat >"$TARGET_DIR/etc/fstab" <<EOF
# /etc/fstab: static file system information for Toren Linux
UUID=$ROOT_UUID / ext4 defaults,noatime 0 1
EOF
	fi
	if [ "$ENCRYPT_DISK" -eq 1 ]; then
		cat >>"$TARGET_DIR/etc/fstab" <<EOF
UUID=$BOOT_UUID /boot ext4 defaults,noatime 0 2
EOF
	fi
	cat >>"$TARGET_DIR/etc/fstab" <<EOF
tmpfs /tmp tmpfs defaults,nosuid,nodev 0 0
EOF
fi

# Set hostname and OS identity
printf '%s\n' "$HOSTNAME_INPUT" > "$TARGET_DIR/etc/hostname"

cat >"$TARGET_DIR/etc/os-release" <<'EOF'
NAME="Toren Linux"
PRETTY_NAME="Toren Linux 0.3.1 Beta"
ID=toren
ID_LIKE="void linux"
VERSION_ID="0.3.1"
VERSION_CODENAME=beta
HOME_URL="https://torenlinux.dev"
SUPPORT_URL="https://github.com/mohitjoer/Toren-Linux/issues"
BUG_REPORT_URL="https://github.com/mohitjoer/Toren-Linux/issues"
EOF

# Purge live installer artifacts and markers
rm -f "$TARGET_DIR/etc/toren-live"
rm -f "$TARGET_DIR/usr/bin/toren-installer" "$TARGET_DIR/usr/bin/toren-image-write"
rm -f "$TARGET_DIR/usr/share/toren/session/toren-live-preload" "$TARGET_DIR/usr/share/toren/session/toren-live-restart"
rm -f "$TARGET_DIR/usr/bin/void-installer"
rm -f "$TARGET_DIR/usr/share/applications/toren-installer.desktop"
rm -f "$TARGET_DIR/home"/*/Desktop/toren-installer.desktop 2>/dev/null || true
rm -f "$TARGET_DIR/etc/skel/Desktop/toren-installer.desktop" 2>/dev/null || true

# Ensure dedicated hardware and docker groups exist on target
chroot "$TARGET_DIR" getent group toren-hw >/dev/null 2>&1 || chroot "$TARGET_DIR" groupadd -r toren-hw
chroot "$TARGET_DIR" getent group docker >/dev/null 2>&1 || chroot "$TARGET_DIR" groupadd -r docker || true

# Record live user hash from running environment to verify against later
LIVE_SHADOW_HASH=$(grep -E '^(anon|toren):' /etc/shadow 2>/dev/null | head -n 1 | cut -d: -f2 || true)

# Mount /dev, /proc, /sys before running chroot commands
mount --bind /dev "$TARGET_DIR/dev"
mount --bind /proc "$TARGET_DIR/proc"
mount --bind /sys "$TARGET_DIR/sys"

# Completely purge live user account, credentials, and live home directory from target
# userdel refuses while the account has a running program, and in the live
# session it always has: its lines are taken out of the files instead.
forget_account() {
	for f in passwd shadow group gshadow subuid subgid; do
		[ -f "$TARGET_DIR/etc/$f" ] || continue
		awk -F: -v OFS=: -v u="$1" -v f="$f" '
			$1 == u { next }
			f == "group" || f == "gshadow" {
				n = split($4, m, ","); out = ""
				for (i = 1; i <= n; i++) if (m[i] != u) out = out (out == "" ? "" : ",") m[i]
				$4 = out
			}
			{ print }' "$TARGET_DIR/etc/$f" >"$TARGET_DIR/etc/$f.new"
		cat "$TARGET_DIR/etc/$f.new" >"$TARGET_DIR/etc/$f"
		rm -f "$TARGET_DIR/etc/$f.new"
	done
}
if [ "$REINSTALL" -eq 1 ]; then
	# /home is still empty here, so this cannot reach anybody's files.
	! mountpoint -q "$TARGET_DIR/home" || { echo "ERROR: /home was attached too early" >&2; exit 1; }
	forget_account anon
	forget_account toren
	reinstall_accounts
	reinstall_settings
fi
[ "$REINSTALL" -eq 1 ] || for live_user in anon toren; do
	if chroot "$TARGET_DIR" id -u "$live_user" >/dev/null 2>&1 && [ "$live_user" != "$USERNAME_INPUT" ]; then
		forget_account "$live_user"
	fi
	if [ "$live_user" != "$USERNAME_INPUT" ]; then
		rm -rf "$TARGET_DIR/home/$live_user"
	else
		rm -rf "$TARGET_DIR/home/$live_user/.config/service" "$TARGET_DIR/home/$live_user/.cache" 2>/dev/null || true
		# All but the marks of the one-time fixes a new account does not need
		find "$TARGET_DIR/home/$live_user/.local/state/toren" -mindepth 1 -maxdepth 1 ! -name migrations -exec rm -rf {} + 2>/dev/null || true
	fi
done

# The OS age counts from the first install: a reinstall keeps @home and makes a
# new /.
[ "$FS_TYPE" != btrfs ] || sed -i '/"OS AGE"/,/}/ s|"folders": "/"|"folders": "/home"|' \
	"$TARGET_DIR/etc/skel/.config/fastfetch/config.jsonc" 2>/dev/null || true

# User account creation on target
if ! chroot "$TARGET_DIR" id -u "$USERNAME_INPUT" >/dev/null 2>&1; then
	chroot "$TARGET_DIR" useradd -m -s /bin/zsh -G wheel,_seatd,video,audio,storage,network,toren-hw "$USERNAME_INPUT"
else
	chroot "$TARGET_DIR" usermod -aG wheel,_seatd,video,audio,storage,network,toren-hw "$USERNAME_INPUT"
fi
if chroot "$TARGET_DIR" getent group bluetooth >/dev/null 2>&1; then
	chroot "$TARGET_DIR" usermod -aG bluetooth "$USERNAME_INPUT" || true
fi

# Materialize toren configuration for newly created user
[ "$REINSTALL" -eq 1 ] || chroot "$TARGET_DIR" su - "$USERNAME_INPUT" -c "toren materialize" 2>/dev/null || true
if [ "$REINSTALL" -eq 0 ] && [ -f "$TARGET_DIR/etc/skel/.zshrc" ] && [ ! -f "$TARGET_DIR/home/$USERNAME_INPUT/.zshrc" ]; then
	cp "$TARGET_DIR/etc/skel/.zshrc" "$TARGET_DIR/home/$USERNAME_INPUT/.zshrc" 2>/dev/null || true
	chroot "$TARGET_DIR" chown -R "$USERNAME_INPUT:$USERNAME_INPUT" "/home/$USERNAME_INPUT" 2>/dev/null || true
fi

# Set password for primary user with explicit SHA512 encryption or pre-computed hash
if [ -n "${USER_PASS_HASH:-}" ]; then
	chroot "$TARGET_DIR" usermod -p "$USER_PASS_HASH" "$USERNAME_INPUT"
else
	printf '%s:%s\n' "$USERNAME_INPUT" "$USER_PASS" | chroot "$TARGET_DIR" chpasswd -c SHA512
fi

# Localization and keymap configuration
if [ -n "${CFG_TIMEZONE:-}" ] && [ -f "$TARGET_DIR/usr/share/zoneinfo/$CFG_TIMEZONE" ]; then
	ln -sf "/usr/share/zoneinfo/$CFG_TIMEZONE" "$TARGET_DIR/etc/localtime"
	sed -i "s|^#\?TIMEZONE=.*|TIMEZONE=\"$CFG_TIMEZONE\"|" "$TARGET_DIR/etc/rc.conf" 2>/dev/null || true
fi
if [ -n "${CFG_KEYMAP:-}" ]; then
	# The answer is an XKB layout name (what the desktop uses). The text console
	# names a few differently, so translate for rc.conf.
	xkb_options=""
	case "$CFG_KEYMAP" in
		gb | uk) console_map=uk xkb_layout=gb ;;
		jp) console_map=jp106 xkb_layout=jp ;;
		latam) console_map=la-latin1 xkb_layout=latam ;;
		br) console_map=br-abnt2 xkb_layout=br ;;
		be) console_map=be-latin1 xkb_layout=be ;;
		ch) console_map=sg xkb_layout=ch ;;
		se) console_map=sv-latin1 xkb_layout=se ;;
		tr) console_map=trq xkb_layout=tr ;;
		ca) console_map=cf xkb_layout=ca ;;
		kr) console_map=us xkb_layout=kr ;;
		# These cannot type a user name or a command, so English comes first and
		# Alt+Shift changes between the two.
		in | ru | ua | gr) console_map=us xkb_layout="us,$CFG_KEYMAP" xkb_options="grp:alt_shift_toggle" ;;
		*) console_map="$CFG_KEYMAP" xkb_layout="$CFG_KEYMAP" ;;
	esac
	sed -i "s/^#\?KEYMAP=.*/KEYMAP=\"$console_map\"/" "$TARGET_DIR/etc/rc.conf" 2>/dev/null || true

	# Weston's greeter (session/toren-greeter) reads /etc/default/keyboard for XKB layout.
	mkdir -p "$TARGET_DIR/etc/default"
	cat >"$TARGET_DIR/etc/default/keyboard" <<KBDEOF
XKBLAYOUT="$xkb_layout"
XKBOPTIONS="$xkb_options"
KBDEOF

	# The desktop: Hyprland reads the layout from the user's generated settings,
	# which toren-hubd renders from desktop.json. Seed both, so the first login
	# already types in the chosen layout and the Hub's Input page shows it.
	user_home="$TARGET_DIR/home/$USERNAME_INPUT"
	if [ -d "$user_home" ] && [ "$xkb_layout" != "us" ]; then
		mkdir -p "$user_home/.config/toren/hyprland"
		if [ ! -s "$user_home/.config/toren/desktop.json" ]; then
			printf '{\n  "desktop": {\n    "input": { "kbLayout": "%s", "kbOptions": "%s" }\n  }\n}\n' "$xkb_layout" "$xkb_options" >"$user_home/.config/toren/desktop.json"
		fi
		printf 'input {\n    kb_layout = %s\n    kb_options = %s\n}\n' "$xkb_layout" "$xkb_options" >>"$user_home/.config/toren/hyprland/settings.conf"
		printf 'hl.config({ input = { kb_layout = "%s", kb_options = "%s" } })\n' "$xkb_layout" "$xkb_options" >>"$user_home/.config/toren/hyprland/settings.lua"
		chroot "$TARGET_DIR" chown -R "$USERNAME_INPUT:$USERNAME_INPUT" "/home/$USERNAME_INPUT/.config" 2>/dev/null || true
	fi
fi
if [ -n "${CFG_LOCALE:-}" ]; then
	echo "LANG=\"$CFG_LOCALE\"" > "$TARGET_DIR/etc/locale.conf"
	# glibc only knows a locale once it is generated: enable it in Void's list
	# and rebuild, or a non-English choice falls back to C.
	if [ -f "$TARGET_DIR/etc/default/libc-locales" ]; then
		loc_line=$(printf '%s' "$CFG_LOCALE" | sed 's/\.UTF-8$//; s/\.utf8$//')
		if ! chroot "$TARGET_DIR" locale -a 2>/dev/null | grep -qiE "^${loc_line}\.utf-?8$"; then
			sed -i "s/^#[[:space:]]*\(${loc_line}\.UTF-8 UTF-8\)/\1/" "$TARGET_DIR/etc/default/libc-locales" 2>/dev/null || true
			chroot "$TARGET_DIR" xbps-reconfigure -f glibc-locales >/dev/null 2>&1 || true
		fi
	fi
fi
if [ -n "${CFG_TIME_FORMAT:-}" ] || [ -n "${CFG_DATE_FORMAT:-}" ]; then
	user_home="$TARGET_DIR/home/$USERNAME_INPUT"
	if [ -d "$user_home" ]; then
		case "${CFG_TIME_FORMAT:-24h}" in
			12h) qt_time_fmt="h:mm ap"; clock_24h="false" ;;
			*)   qt_time_fmt="hh:mm";   clock_24h="true" ;;
		esac
		case "${CFG_DATE_FORMAT:-dmy}" in
			mdy) qt_short_date="MM/dd"; qt_date="ddd, MM/dd";       qt_year_date="MM/dd/yyyy" ;;
			ymd) qt_short_date="MM-dd"; qt_date="ddd, yyyy-MM-dd";  qt_year_date="yyyy-MM-dd" ;;
			*)   qt_short_date="dd/MM"; qt_date="ddd, dd/MM";       qt_year_date="dd/MM/yyyy" ;;
		esac
		mkdir -p "$user_home/.config/toren/desktop"
		cfg_json="$user_home/.config/toren/desktop/config.json"
		if [ ! -s "$cfg_json" ]; then
			printf '{\n  "time": {\n    "format": "%s",\n    "shortDateFormat": "%s",\n    "dateFormat": "%s",\n    "dateWithYearFormat": "%s"\n  }\n}\n' \
				"$qt_time_fmt" "$qt_short_date" "$qt_date" "$qt_year_date" >"$cfg_json"
		elif command -v python3 >/dev/null 2>&1; then
			python3 - "$cfg_json" "$qt_time_fmt" "$qt_short_date" "$qt_date" "$qt_year_date" <<'PYEOF' 2>/dev/null || true
import json, sys
path, tf, sf, df, yf = sys.argv[1:6]
with open(path, "r", encoding="utf-8") as f:
    doc = json.load(f)
if not isinstance(doc, dict):
    doc = {}
t = doc.get("time")
if not isinstance(t, dict):
    t = {}
t["format"] = tf
t["shortDateFormat"] = sf
t["dateFormat"] = df
t["dateWithYearFormat"] = yf
doc["time"] = t
with open(path, "w", encoding="utf-8") as f:
    json.dump(doc, f, indent=2)
    f.write("\n")
PYEOF
		fi
		if [ -n "${CFG_TIME_FORMAT:-}" ]; then
			widgets_json="$user_home/.config/toren/widgets.json"
			if [ ! -s "$widgets_json" ]; then
				printf '{\n  "clock24h": %s\n}\n' "$clock_24h" >"$widgets_json"
			elif command -v python3 >/dev/null 2>&1; then
				python3 - "$widgets_json" "$clock_24h" <<'PYEOF' 2>/dev/null || true
import json, sys
path, c24 = sys.argv[1], sys.argv[2] == "true"
with open(path, "r", encoding="utf-8") as f:
    doc = json.load(f)
if not isinstance(doc, dict):
    doc = {}
doc["clock24h"] = c24
with open(path, "w", encoding="utf-8") as f:
    json.dump(doc, f, indent=2)
    f.write("\n")
PYEOF
			fi
		fi
		chroot "$TARGET_DIR" chown -R "$USERNAME_INPUT:$USERNAME_INPUT" "/home/$USERNAME_INPUT/.config" 2>/dev/null || true
	fi
fi

# Configure root password or lock root account
if [ -n "$ROOT_PASS" ]; then
	printf 'root:%s\n' "$ROOT_PASS" | chroot "$TARGET_DIR" chpasswd -c SHA512
else
	chroot "$TARGET_DIR" usermod -p '!' root
fi

# Clean up any shadow/passwd backup files that might contain the live hash
rm -f "$TARGET_DIR/etc/shadow-" "$TARGET_DIR/etc/passwd-" "$TARGET_DIR/etc/group-" "$TARGET_DIR/etc/gshadow-"

# Purge live-only configurations, live sudoers, polkit rules, and live tty1 autologin from installed system
rm -f "$TARGET_DIR/etc/sudoers.d/99-toren-live" "$TARGET_DIR/etc/sudoers.d/99-void-live" "$TARGET_DIR/etc/sudoers.d/"*live*
rm -f "$TARGET_DIR/etc/polkit-1/rules.d/toren-live.rules"
rm -f "$TARGET_DIR/etc/default/live.conf"
rm -f "$TARGET_DIR/etc/profile.d/toren-autologin.sh"
if [ -f "$TARGET_DIR/etc/zsh/zprofile" ]; then
	sed -i '/toren-autologin\.sh/d' "$TARGET_DIR/etc/zsh/zprofile"
fi
[ "$REINSTALL" -eq 1 ] || touch "$TARGET_DIR/home/$USERNAME_INPUT/.hushlogin" 2>/dev/null || true
touch "$TARGET_DIR/etc/skel/.hushlogin" 2>/dev/null || true
rm -rf "$TARGET_DIR/tmp"/* "$TARGET_DIR/var/tmp"/*

# Leave tty1 as a clean fallback console without autologin: greetd owns both
# encrypted (one-shot [initial_session]) and unencrypted Wayland sessions on
# vt7, so login and logout never drop onto or flash a tty1 terminal shell.
mkdir -p "$TARGET_DIR/etc/sv/agetty-tty1"
cat >"$TARGET_DIR/etc/sv/agetty-tty1/conf" <<'AGETTY'
GETTY_ARGS="--noclear"
BAUD_RATE=38400
TERM_NAME=linux
AGETTY

# Start Plymouth's shutdown splash before runit stage 3 tears down services so
# reboot and poweroff never expose scrolling terminal output.
if [ ! -f "$TARGET_DIR/etc/rc.shutdown" ] || ! grep -q 'plymouth' "$TARGET_DIR/etc/rc.shutdown"; then
	[ -f "$TARGET_DIR/etc/rc.shutdown" ] || printf '#!/bin/sh\n' >"$TARGET_DIR/etc/rc.shutdown"
	cat >>"$TARGET_DIR/etc/rc.shutdown" <<'RCSHUTDOWN'
if command -v plymouthd >/dev/null 2>&1 && command -v plymouth >/dev/null 2>&1; then
	timeout 2 chvt 1 2>/dev/null || true
	if ! plymouth --ping 2>/dev/null; then
		plymouthd --mode=shutdown 2>/dev/null || true
	fi
	plymouth --show-splash 2>/dev/null || true
fi
RCSHUTDOWN
	chmod 0755 "$TARGET_DIR/etc/rc.shutdown"
fi

# Replace live MOTD, issue, and issue.net with installed system banners
cat >"$TARGET_DIR/etc/motd" <<'MOTD'
       #                    #         Toren Linux 0.3.1 Beta
     %##                    ##%       https://torenlinux.dev
    ####   %%%%%%%%%%%%%%   ####
  ######% %%%%%%%%%%%%%%%% %######    Robust. Minimal. Kinetic.
%###########% %%%%%%%%  ###########%
 %###########          ###########%
     ########  @@@@@@  ########
   %% ########%      %######## %%%
   %%  %%##################%%% %%%
   %% ##     %########%     ## %%%
   %% ####%%%%%      %%%%%#### %%
       %####################%
      %%  %##############%  %%
       ### ############## %##
       %##  ############  ###
        ###  %        %  ###
         %################%
           %############%
             ##########
MOTD

cat >"$TARGET_DIR/etc/issue" <<'ISSUE'
       #                    #         Toren Linux 0.3.1 Beta (\m)
     %##                    ##%       Kernel \r on an \m (\l)
    ####   %%%%%%%%%%%%%%   ####
  ######% %%%%%%%%%%%%%%%% %######    Robust. Minimal. Kinetic.
%###########% %%%%%%%%  ###########%  https://torenlinux.dev
 %###########          ###########%
     ########  @@@@@@  ########
   %% ########%      %######## %%%
   %%  %%##################%%% %%%
   %% ##     %########%     ## %%%
   %% ####%%%%%      %%%%%#### %%
       %####################%
      %%  %##############%  %%
       ### ############## %##
       %##  ############  ###
        ###  %        %  ###
         %################%
           %############%
             ##########
ISSUE
cp "$TARGET_DIR/etc/motd" "$TARGET_DIR/etc/issue.net"

# Strict sudoers configuration: require password for wheel group (NO NOPASSWD)
mkdir -p "$TARGET_DIR/etc/sudoers.d"
chmod 0750 "$TARGET_DIR/etc/sudoers.d"
echo '%wheel ALL=(ALL:ALL) ALL' > "$TARGET_DIR/etc/sudoers.d/wheel"
chmod 0440 "$TARGET_DIR/etc/sudoers.d/wheel"
if [ -f "$TARGET_DIR/etc/sudoers" ]; then
	sed -i '/NOPASSWD/d' "$TARGET_DIR/etc/sudoers"
fi

# The session dismisses the boot splash before the compositor claims KMS, and
# plymouthd runs as root, so the wheel group gets exactly these commands without
# a password. Every other sudo call still asks for one. The drop-in name sorts
# after "wheel" on purpose: sudo applies the LAST matching entry, so a file
# sorted before wheel would be overridden by wheel's password rule.
cat >"$TARGET_DIR/etc/sudoers.d/zz-toren-session" <<'SUDOERS'
# Toren's session: the boot splash is dismissed by toren-session before the
# compositor claims KMS. plymouthd runs as root, so these exact commands are
# the only passwordless privileges the session needs. Both spellings are
# granted because sudo resolves a bare name through secure_path, where
# /usr/sbin precedes /usr/bin. The file name sorts after "wheel" because
# sudo applies the last matching sudoers entry.
Cmnd_Alias TOREN_SESSION_PLYMOUTH = /usr/bin/plymouth deactivate, /usr/sbin/plymouth deactivate, /usr/bin/plymouth --quit, /usr/sbin/plymouth --quit, /usr/bin/plymouth --quit --wait, /usr/sbin/plymouth --quit --wait, /usr/bin/plymouth --quit --retain-splash, /usr/sbin/plymouth --quit --retain-splash, /usr/bin/plymouth --quit --retain-splash --wait, /usr/sbin/plymouth --quit --retain-splash --wait, /usr/bin/killall -9 plymouthd, /usr/sbin/killall -9 plymouthd, /usr/bin/pkill -9 -x plymouthd, /usr/sbin/pkill -9 -x plymouthd
%wheel ALL=(root) NOPASSWD: TOREN_SESSION_PLYMOUTH
SUDOERS
chmod 0440 "$TARGET_DIR/etc/sudoers.d/zz-toren-session"

# Enable core system runit services
mkdir -p "$TARGET_DIR/etc/runit/runsvdir/default"
for svc in dbus seatd elogind udevd NetworkManager bluetoothd acpid turnstiled tlp zramen ananicy-cpp chronyd nftables cupsd toren-sysd toren-boot-guard socklog-unix nanoklogd earlyoom toren-maintenance thermald; do
	if [ -d "$TARGET_DIR/etc/sv/$svc" ]; then
		ln -sf "/etc/sv/$svc" "$TARGET_DIR/etc/runit/runsvdir/default/$svc"
	fi
done
if [ -x "$TARGET_DIR/usr/bin/scx_lavd" ] && [ -d "$TARGET_DIR/etc/sv/scx-lavd" ]; then
	ln -sf /etc/sv/scx-lavd "$TARGET_DIR/etc/runit/runsvdir/default/scx-lavd"
fi

# Ensure wpa_supplicant does not run as a standalone service (managed by NetworkManager)
rm -f "$TARGET_DIR/etc/runit/runsvdir/default/wpa_supplicant" "$TARGET_DIR/var/service/wpa_supplicant"

# Configure greetd with Toren's greeter for both encrypted and unencrypted
# installs. greetd owns vt7 and runs session/toren-greeter, a kiosk Weston with
# the Quickshell login surface on it, authenticating through the greetd PAM
# service.
#
# On encrypted installs LUKS unlock already authenticated the user, so the
# [initial_session] starts Toren once per boot without another password. greetd
# records that it ran in /run, so a logout lands on the greeter instead of
# looping back into the desktop.
if [ -f "$TARGET_DIR/usr/share/toren/session/greetd/config.toml" ] && \
   [ -f "$TARGET_DIR/usr/share/toren/session/greetd/sudoers" ] && \
   [ -f "$TARGET_DIR/usr/share/toren/greeter/shell.qml" ] && \
   [ -x "$TARGET_DIR/usr/share/toren/session/toren-greeter" ] && \
   [ -x "$TARGET_DIR/usr/share/toren/session/toren-session" ] && \
   [ -x "$TARGET_DIR/usr/bin/greetd" ] && \
   [ -x "$TARGET_DIR/usr/bin/quickshell" ] && \
   [ -x "$TARGET_DIR/usr/bin/weston" ] && \
   [ -d "$TARGET_DIR/etc/sv/greetd" ]; then
	mkdir -p "$TARGET_DIR/etc/greetd"
	install -m 0644 "$TARGET_DIR/usr/share/toren/session/greetd/config.toml" "$TARGET_DIR/etc/greetd/config.toml"
	# The image uses seatd, and the greeter's Weston needs the seat socket just
	# as a user's compositor does. Void's greetd package puts _greeter in video
	# only, so add the seat group here; the wrapper still falls back to logind.
	if grep -q '^_greeter:' "$TARGET_DIR/etc/passwd"; then
		chroot "$TARGET_DIR" usermod -aG _seatd _greeter 2>/dev/null || true
	fi
	if [ "$ENCRYPT_DISK" -eq 1 ]; then
		cat >>"$TARGET_DIR/etc/greetd/config.toml" <<GREETDAUTOLOGIN

[initial_session]
command = "/usr/share/toren/session/toren-session"
user = "$USERNAME_INPUT"
GREETDAUTOLOGIN
	fi
	# Power buttons and the boot-splash handoff for the unprivileged _greeter.
	install -m 0440 "$TARGET_DIR/usr/share/toren/session/greetd/sudoers" "$TARGET_DIR/etc/sudoers.d/zz-toren-greeter"
	# `toren greeter wallpaper` copies the chosen picture here so _greeter can
	# read it before any account is authenticated. The package's still is the
	# default; an empty directory is enough.
	install -d -m 0755 "$TARGET_DIR/var/lib/toren/greeter"
	rm -f "$TARGET_DIR/etc/sv/greetd/down"
	ln -sf /etc/sv/greetd "$TARGET_DIR/etc/runit/runsvdir/default/greetd"
	# A machine installed over an older image may still carry SDDM's wiring.
	rm -f "$TARGET_DIR/etc/runit/runsvdir/default/sddm" \
		"$TARGET_DIR/etc/sddm.conf.d/10-toren.conf" \
		"$TARGET_DIR/etc/sddm.conf.d/20-toren-autologin.conf"
fi

# Package mirror probing is handled on the installed system by toren-maintenance
# so installation does not stall for up to 15s probing mirrors.

# Layer 3 Tuning: Configure zramen zstd compression
mkdir -p "$TARGET_DIR/etc/sv/zramen"
cat >"$TARGET_DIR/etc/sv/zramen/conf" <<'ZRAMCONF'
export ZRAM_COMP_ALGORITHM=zstd
export ZRAM_SIZE=50
export ZRAM_PRIORITY=32767
ZRAMCONF

# Layer 3 Tuning: Avoid global ld.so.preload (opt-in runner /usr/bin/with-mimalloc provided)
rm -f "$TARGET_DIR/etc/ld.so.preload"

# Configure GRUB bootloader identity
mkdir -p "$TARGET_DIR/etc/default"
OS_PROBER_DISABLE="true"
GRUB_WAIT=1
GRUB_STYLE="hidden"
[ "$DUAL_BOOT" -eq 1 ] && OS_PROBER_DISABLE="false" && GRUB_WAIT=3 && GRUB_STYLE="menu"
GRUB_DEF_MODE="saved"
GRUB_SAVE_DEFAULT="true"
if [ "$FS_TYPE" = "btrfs" ] && [ "$ENCRYPT_DISK" -eq 0 ]; then
	# GRUB cannot write grubenv on Btrfs ("sparse file not allowed")
	GRUB_DEF_MODE="0"
	GRUB_SAVE_DEFAULT="false"
fi
cat >"$TARGET_DIR/etc/default/grub" <<GRUBDEF
GRUB_DISTRIBUTOR="Toren Linux"
GRUB_DEFAULT=$GRUB_DEF_MODE
GRUB_SAVEDEFAULT=$GRUB_SAVE_DEFAULT
GRUB_TIMEOUT=$GRUB_WAIT
GRUB_TIMEOUT_STYLE=$GRUB_STYLE
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash loglevel=3 rd.udev.log_level=3 udev.log_level=3 rd.plymouth=1 plymouth.enable=1 plymouth.ignore-serial-consoles vt.global_cursor_default=0 fbcon=nodefer console=tty0 preempt=full nowatchdog"
GRUB_DISABLE_OS_PROBER=$OS_PROBER_DISABLE
GRUBDEF

if [ "$ENCRYPT_DISK" -eq 1 ]; then
	cat >>"$TARGET_DIR/etc/default/grub" <<EOF
GRUB_CMDLINE_LINUX="rd.luks.uuid=$LUKS_UUID rd.luks.allow-discards"
EOF
fi

# Ensure Plymouth theme and dracut configuration exist on installed target
mkdir -p "$TARGET_DIR/etc/plymouth" "$TARGET_DIR/etc/dracut.conf.d"
printf 'compress="zstd -3 -T0"\n' >"$TARGET_DIR/etc/dracut.conf.d/10-toren-zstd.conf"
cat >"$TARGET_DIR/etc/plymouth/plymouthd.conf" <<'EOF'
[Daemon]
Theme=toren
ShowDelay=0
DeviceTimeout=2
EOF

cat >"$TARGET_DIR/etc/dracut.conf.d/50-plymouth.conf" <<'EOF'
add_dracutmodules+=" plymouth "
add_drivers+=" vboxvideo vmwgfx bochs virtio_gpu qxl simpledrm "
install_optional_items+=" /usr/lib/plymouth/script.so /usr/lib/plymouth/label.so /usr/lib/plymouth/label-pango.so /usr/lib/plymouth/renderers/frame-buffer.so /etc/fonts/fonts.conf /etc/fonts/local.conf /usr/share/fonts/TTF/DejaVuSans.ttf /usr/share/fonts/TTF/DejaVuSans-Bold.ttf /usr/share/fonts/TTF/DejaVuSansMono.ttf "
EOF

if [ -d "$TARGET_DIR/usr/share/plymouth/themes/toren" ]; then
	ln -sf /usr/share/plymouth/themes/toren/toren.plymouth "$TARGET_DIR/usr/share/plymouth/themes/default.plymouth" 2>/dev/null || true
fi
chroot "$TARGET_DIR" plymouth-set-default-theme toren 2>/dev/null || true

# Apply hardware quirks across matched layers if this machine matches known profiles
if [ -x "$TARGET_DIR/usr/bin/toren" ]; then
	chroot "$TARGET_DIR" /usr/bin/toren hardware quirks apply >/dev/null 2>&1 || true
fi

printf "${GREEN}✓ Host, services, and accounts configured.${RESET}\n"

step_done
printf "${WHITE}${BOLD}[4.5/5] Regenerating initramfs for installed kernel...${RESET}\n"
KERNEL_PKG=$(chroot "$TARGET_DIR" xbps-query -l 2>/dev/null | grep -E '^ii linux[0-9]' | awk '{print $2}' | cut -d- -f1 | head -n1 || echo "linux")
[ -z "$KERNEL_PKG" ] && KERNEL_PKG="linux"

# Host-only: the initramfs holds the drivers this machine uses, not every
# driver there is, so it builds in a fraction of the time, is a fraction of the
# size, and boots faster; the setting stays for later kernel updates. dracut
# runs once, directly: xbps-reconfigure -f also reran every kernel hook,
# grub-mkconfig among them, which step 5 runs anyway.
# The modules between the root disk and the CPU (NVMe, AHCI, USB storage...),
# read from sysfs and named for dracut, so host-only never leaves out what it
# takes to reach the disk. Built-in drivers have no module and are skipped.
DISK_MODULES=$(
	d=$(readlink -f "/sys/class/block/${TARGET_DISK##*/}" 2>/dev/null || true)
	while [ -n "$d" ] && [ "$d" != "/" ] && [ "$d" != "/sys" ]; do
		[ -L "$d/driver/module" ] && basename "$(readlink -f "$d/driver/module")"
		d=${d%/*}
	done | sort -u | tr '\n' ' '
)
cat >"$TARGET_DIR/etc/dracut.conf.d/20-toren-hostonly.conf" <<HOSTONLY
hostonly="yes"
hostonly_cmdline="no"
add_drivers+=" $DISK_MODULES "
HOSTONLY
# A second, NVIDIA card is left out of the initramfs: its firmware, nouveau's or the
# official driver's, makes the image three to four times as large, and the boot waits for the card to start. toren-boot-guard
# loads it beside the login screen. A card that drives the screen itself stays in.
nvidia_is_second() {
	screen=0
	second=0
	for d in /sys/bus/pci/devices/*; do
		case "$(cat "$d/class" 2>/dev/null)" in 0x03*) ;; *) continue ;; esac
		case "$(cat "$d/vendor" 2>/dev/null)-$(cat "$d/boot_vga" 2>/dev/null)" in
			0x10de-1) return 1 ;;
			0x10de-*) second=1 ;;
			0x8086-1 | 0x1002-1) screen=1 ;;
		esac
	done
	[ "$screen" -eq 1 ] && [ "$second" -eq 1 ]
}
if nvidia_is_second; then
	printf 'omit_drivers+=" nouveau nvidia nvidia_drm nvidia_modeset nvidia_uvm "\n' >"$TARGET_DIR/etc/dracut.conf.d/30-toren-second-gpu.conf"
	mkdir -p "$TARGET_DIR/etc/modprobe.d"
	printf '# toren-boot-guard loads it, so that the boot does not wait for the card\nblacklist nouveau\nblacklist nvidia\nblacklist nvidia_drm\n' >"$TARGET_DIR/etc/modprobe.d/toren-second-gpu.conf"
fi
# dracut reads udev's view of the devices from /run; give the chroot the live one.
mount --bind /run "$TARGET_DIR/run" 2>/dev/null && RUN_BOUND=1 || RUN_BOUND=0
INITRD_OK=0
initramfs_has_crypt_btrfs() {
	initrd="$1"
	[ -f "$TARGET_DIR/etc/toren/initramfs-crypt-btrfs" ] && return 0
	command -v lsinitrd >/dev/null 2>&1 || return 1
	contents=$(lsinitrd "$initrd" 2>/dev/null || true)
	echo "$contents" | grep -qE '(^|/)(crypt|cryptsetup)(/|$)' || echo "$contents" | grep -q 'cryptsetup' || return 1
	echo "$contents" | grep -qE '(^|/)btrfs(\.ko|/|$)' || return 1
}
for kver_dir in "$TARGET_DIR"/usr/lib/modules/*; do
	[ -d "$kver_dir" ] || continue
	kver=${kver_dir##*/}
	if initramfs_has_crypt_btrfs "$TARGET_DIR/boot/initramfs-$kver.img"; then
		INITRD_OK=1
		mkdir -p "$TARGET_DIR/var/lib/toren/maintenance"
		: >"$TARGET_DIR/var/lib/toren/maintenance/hostonly-initramfs-pending"
		printf "  Reusing existing initramfs for %s (crypt+btrfs present).\n" "$kver"
	elif chroot "$TARGET_DIR" dracut --force --hostonly "/boot/initramfs-$kver.img" "$kver" >/dev/null 2>&1; then
		INITRD_OK=1
		printf "  Built a host-only initramfs for %s (disk drivers: %s).\n" "$kver" "${DISK_MODULES:-built in}"
	fi
done
[ "$RUN_BOUND" -eq 1 ] && umount "$TARGET_DIR/run" 2>/dev/null || true
if [ "$INITRD_OK" -eq 0 ]; then
	# Fall back to the generic image the old way.
	rm -f "$TARGET_DIR/etc/dracut.conf.d/20-toren-hostonly.conf"
	if chroot "$TARGET_DIR" xbps-reconfigure -f "$KERNEL_PKG" >/dev/null 2>&1; then
		printf "  Regenerated initramfs via xbps-reconfigure.\n"
	elif chroot "$TARGET_DIR" dracut --force >/dev/null 2>&1; then
		printf "  Regenerated initramfs via dracut.\n"
	fi
fi

# Verify kernel and initramfs exist
KERNEL_IMG=$(ls "$TARGET_DIR/boot"/vmlinuz* 2>/dev/null | head -n1 || true)
INITRD_IMG=$(ls "$TARGET_DIR/boot"/initramfs* 2>/dev/null | head -n1 || true)
if [ -z "$KERNEL_IMG" ] || [ -z "$INITRD_IMG" ]; then
	echo "ERROR: Kernel image or initramfs not found in $TARGET_DIR/boot after regeneration!" >&2
	exit 1
fi
printf "${GREEN}✓ Kernel and initramfs verified in /boot.${RESET}\n"

step_done
printf "${WHITE}${BOLD}[5/5] Installing bootloader (%s)...${RESET}\n" "$BOOT_DISPLAY"

[ "$REINSTALL" -eq 0 ] || reinstall_swap

# The Toren snapshot GRUB snippet goes into /etc/grub.d before grub-mkconfig
# runs, so the first grub.cfg already has it.
if [ -d "$TARGET_DIR/usr/share/toren/session/grub" ]; then
	mkdir -p "$TARGET_DIR/etc/grub.d"
	cp "$TARGET_DIR/usr/share/toren/session/grub"/* "$TARGET_DIR/etc/grub.d/" 2>/dev/null || true
	chmod +x "$TARGET_DIR/etc/grub.d"/40_toren_snapshots 2>/dev/null || true
fi

# GRUB's "Loading Linux ..." lines stay on screen until the splash starts.
if [ -f "$TARGET_DIR/etc/grub.d/10_linux" ]; then
	sed -i "/^[[:space:]]*echo[[:space:]]*'\$(echo \"\$message\" | grub_quote)'\$/d" "$TARGET_DIR/etc/grub.d/10_linux"
fi

if [ "$IS_UEFI" -eq 1 ]; then
	if [ -d /sys/firmware/efi/efivars ]; then
		mkdir -p "$TARGET_DIR/sys/firmware/efi/efivars"
		mount -t efivarfs efivarfs "$TARGET_DIR/sys/firmware/efi/efivars" 2>/dev/null || true
	fi
	if ! chroot "$TARGET_DIR" grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=Toren --recheck; then
		# Some firmware keeps no new boot entry (its memory is full or locked). Where
		# this install also writes EFI/BOOT/BOOTX64.EFI, which firmware starts
		# without an entry, that is no reason to fail at the last step.
		[ "$DUAL_BOOT" -eq 0 ] && { [ "$REINSTALL" -eq 0 ] || [ "${RS_FALLBACK:-0}" -eq 1 ]; } || exit 1
		printf "${YELLOW}  The firmware did not save a boot entry; Toren starts as the disk's default instead.${RESET}\n"
		chroot "$TARGET_DIR" grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=Toren --recheck --no-nvram
	fi
	mkdir -p "$TARGET_DIR/boot/efi/EFI/BOOT"
	if { [ "$REINSTALL" -eq 0 ] && [ "$DUAL_BOOT" -eq 0 ]; } || [ "${RS_FALLBACK:-0}" -eq 1 ]; then
		if [ -f "$TARGET_DIR/boot/efi/EFI/Toren/grubx64.efi" ]; then
			cp -f "$TARGET_DIR/boot/efi/EFI/Toren/grubx64.efi" "$TARGET_DIR/boot/efi/EFI/BOOT/BOOTX64.EFI"
		elif [ -f "$TARGET_DIR/boot/efi/EFI/toren/grubx64.efi" ]; then
			cp -f "$TARGET_DIR/boot/efi/EFI/toren/grubx64.efi" "$TARGET_DIR/boot/efi/EFI/BOOT/BOOTX64.EFI"
		fi
	else
		printf "  Dual-boot mode: preserving existing fallback bootloader at EFI/BOOT/BOOTX64.EFI\n"
	fi
	chroot "$TARGET_DIR" grub-mkconfig -o /boot/grub/grub.cfg

	# os-prober inside the chroot can miss Windows. Each EFI system found from
	# the live system that grub.cfg does not chainload gets its own entry in
	# custom.cfg, which GRUB's 41_custom reads at boot (and keeps across updates).
	if [ "$DUAL_BOOT" -eq 1 ] && [ -n "$OTHER_OSES" ]; then
		: >"$TARGET_DIR/boot/grub/custom.cfg.new"
		printf '%s\n' "$OTHER_OSES" | while IFS= read -r line; do
			kind=${line##*:}
			[ "$kind" = "efi" ] || continue
			loc=${line%%:*}
			esp_dev=${loc%%@*}
			efi_path=${loc#*@}
			[ "$efi_path" != "$loc" ] || continue
			grep -qiF "$efi_path" "$TARGET_DIR/boot/grub/grub.cfg" 2>/dev/null && continue
			esp_uuid=$(blkid -s UUID -o value "$esp_dev" 2>/dev/null || true)
			[ -n "$esp_uuid" ] || continue
			rest=${line#*:}
			title=$(printf '%s' "${rest%%:*}" | tr -d "'")
			cat >>"$TARGET_DIR/boot/grub/custom.cfg.new" <<CUSTOM
menuentry '$title' --class windows --class os {
	insmod part_gpt
	insmod fat
	search --no-floppy --fs-uuid --set=root $esp_uuid
	chainloader $efi_path
}
CUSTOM
			printf "  Added to the boot menu: %s\n" "$title"
		done
		if [ -s "$TARGET_DIR/boot/grub/custom.cfg.new" ]; then
			mv "$TARGET_DIR/boot/grub/custom.cfg.new" "$TARGET_DIR/boot/grub/custom.cfg"
		else
			rm -f "$TARGET_DIR/boot/grub/custom.cfg.new"
		fi
	fi
else
	chroot "$TARGET_DIR" grub-install --target=i386-pc --recheck "$TARGET_DISK"
	chroot "$TARGET_DIR" grub-mkconfig -o /boot/grub/grub.cfg
fi


printf "${GREEN}✓ Bootloader successfully installed.${RESET}\n"
step_done

# The system on the disk is complete and starts at this point, so whatever goes
# wrong here (no internet, a slow server) leaves it on the standard kernel.
install_newest_kernel() {
	printf "${WHITE}${BOLD}[Kernel] Installing the newest Linux kernel...${RESET}\n"
	run_bound=0
	mount --bind /run "$TARGET_DIR/run" 2>/dev/null && run_bound=1
	resolv="$TARGET_DIR/etc/resolv.conf"
	rm -f "$resolv.toren"
	[ ! -e "$resolv" ] && [ ! -L "$resolv" ] || mv "$resolv" "$resolv.toren"
	cat /etc/resolv.conf >"$resolv" 2>/dev/null || true
	# What --fetch-kernel has, or is still downloading. xbps checks each file's
	# signature again, and downloads what is missing.
	if [ -e "$KERNEL_CACHE/lock" ]; then
		flock -w 1500 "$KERNEL_CACHE/lock" true || true
		mkdir -p "$TARGET_DIR/var/cache/xbps"
		cp "$KERNEL_CACHE"/*.xbps "$KERNEL_CACHE"/*.sig2 "$TARGET_DIR/var/cache/xbps/" 2>/dev/null || true
		cp -a /var/db/xbps/http* "$TARGET_DIR/var/db/xbps/" 2>/dev/null || true
	fi
	got=1
	# xbps installs nothing while an update of itself is waiting.
	if timeout 300 chroot "$TARGET_DIR" xbps-install -Syu xbps &&
		timeout 1500 chroot "$TARGET_DIR" /usr/bin/toren kernel set linux-mainline; then
		image=$(chroot "$TARGET_DIR" /usr/bin/toren kernel image linux-mainline || true)
		kver=${image##*/vmlinuz-}
		[ -n "$kver" ] && [ -s "$TARGET_DIR/boot/initramfs-$kver.img" ] && got=0
	fi
	if [ "$got" -eq 0 ]; then
		printf "${GREEN}✓ Linux %s starts by default; the standard kernel stays in the boot menu.${RESET}\n" "$kver"
	else
		chroot "$TARGET_DIR" /usr/bin/toren kernel set linux >/dev/null 2>&1 || true
		printf "${YELLOW}  The newest kernel could not be installed, so Toren uses the standard one.${RESET}\n"
		printf "  Try again later in Settings > System > Linux kernel.\n"
	fi
	rm -f "$TARGET_DIR"/var/cache/xbps/linux* "$resolv"
	[ ! -e "$resolv.toren" ] && [ ! -L "$resolv.toren" ] || mv "$resolv.toren" "$resolv"
	[ "$run_bound" -eq 0 ] || umount "$TARGET_DIR/run" 2>/dev/null || umount -l "$TARGET_DIR/run" 2>/dev/null || true
}
if [ "$KERNEL_CHOICE" = newest ]; then
	install_newest_kernel
	step_done
fi
printf "  Whole install took %s s.\n" "$(($(date +%s) - INSTALL_T0))"

# ── POST-INSTALLATION VERIFICATION ─────────────────────────────────────────
printf "\n${WHITE}╭──────────────────────────────────────────────────────────────╮
│                POST-INSTALLATION VERIFICATION                │
├──────────────────────────────────────────────────────────────┤${RESET}\n"

V_FSTAB="FAIL"
if grep -q "UUID=" "$TARGET_DIR/etc/fstab" && ! grep -q "UUID= " "$TARGET_DIR/etc/fstab"; then
	V_FSTAB="PASS"
fi

V_GRUB="FAIL"
if [ -s "$TARGET_DIR/boot/grub/grub.cfg" ]; then
	V_GRUB="PASS"
fi

V_KERNEL="FAIL"
if [ -n "$KERNEL_IMG" ] && [ -n "$INITRD_IMG" ]; then
	V_KERNEL="PASS"
fi

V_USER="FAIL"
if chroot "$TARGET_DIR" id -u "$USERNAME_INPUT" >/dev/null 2>&1; then
	TARGET_USER_HASH=$(grep "^${USERNAME_INPUT}:" "$TARGET_DIR/etc/shadow" 2>/dev/null | cut -d: -f2 || true)
	if [ -n "$TARGET_USER_HASH" ] && \
	   [ "$TARGET_USER_HASH" != "!" ] && \
	   [ "$TARGET_USER_HASH" != "*" ] && \
	   [ "$(printf '%s' "$TARGET_USER_HASH" | cut -c1)" != "!" ] && \
	   { [ -z "$LIVE_SHADOW_HASH" ] || [ "$TARGET_USER_HASH" != "$LIVE_SHADOW_HASH" ]; }; then
		V_USER="PASS"
	fi
fi

V_SERVICES="FAIL"
if [ -L "$TARGET_DIR/etc/runit/runsvdir/default/dbus" ] && [ -L "$TARGET_DIR/etc/runit/runsvdir/default/seatd" ]; then
	# A login screen must actually be enabled. Prefer the complete greetd
	# stack, and accept a working SDDM only when the installer deliberately
	# kept it because the greeter stack was incomplete.
	if [ -L "$TARGET_DIR/etc/runit/runsvdir/default/greetd" ] && \
	   [ -f "$TARGET_DIR/etc/greetd/config.toml" ] && \
	   grep -q '^command = "/usr/share/toren/session/toren-greeter"$' "$TARGET_DIR/etc/greetd/config.toml" 2>/dev/null && \
	   [ -x "$TARGET_DIR/usr/bin/greetd" ] && \
	   [ -x "$TARGET_DIR/usr/bin/quickshell" ] && \
	   [ -x "$TARGET_DIR/usr/bin/weston" ] && \
	   [ -f "$TARGET_DIR/usr/share/toren/greeter/shell.qml" ] && \
	   [ -x "$TARGET_DIR/usr/share/toren/session/toren-greeter" ] && \
	   [ -x "$TARGET_DIR/usr/share/toren/session/toren-session" ] && \
	   [ -f "$TARGET_DIR/etc/sudoers.d/zz-toren-greeter" ]; then
		V_SERVICES="PASS"
	elif [ -L "$TARGET_DIR/etc/runit/runsvdir/default/sddm" ] && \
	     [ -x "$TARGET_DIR/usr/bin/sddm" ]; then
		V_SERVICES="PASS"
	fi
fi

V_CRYPT="N/A"
if [ "$ENCRYPT_DISK" -eq 1 ]; then
	V_CRYPT="FAIL"
	if [ -s "$TARGET_DIR/etc/crypttab" ] && grep -q "$LUKS_UUID" "$TARGET_DIR/etc/crypttab"; then
		if [ -f "$TARGET_DIR/etc/toren/initramfs-crypt-btrfs" ] || lsinitrd "$INITRD_IMG" 2>/dev/null | grep -qE "crypt|cryptsetup"; then
			V_CRYPT="PASS"
		fi
	fi
fi

printf "${WHITE}│${RESET} [1] /etc/fstab UUIDs:       ${BOLD}%-33s${RESET} ${WHITE}│${RESET}\n" "$V_FSTAB"
printf "${WHITE}│${RESET} [2] /boot/grub/grub.cfg:    ${BOLD}%-33s${RESET} ${WHITE}│${RESET}\n" "$V_GRUB"
printf "${WHITE}│${RESET} [3] Kernel & Initramfs:     ${BOLD}%-33s${RESET} ${WHITE}│${RESET}\n" "$V_KERNEL"
printf "${WHITE}│${RESET} [4] Primary User Created:   ${BOLD}%-33s${RESET} ${WHITE}│${RESET}\n" "$V_USER ($USERNAME_INPUT)"
printf "${WHITE}│${RESET} [5] Runit Services Linked:  ${BOLD}%-33s${RESET} ${WHITE}│${RESET}\n" "$V_SERVICES"
if [ "$ENCRYPT_DISK" -eq 1 ]; then
	printf "${WHITE}│${RESET} [6] LUKS & Crypttab:        ${BOLD}%-33s${RESET} ${WHITE}│${RESET}\n" "$V_CRYPT"
fi
printf "${WHITE}╰──────────────────────────────────────────────────────────────╯${RESET}\n\n"

if [ "$V_FSTAB" != "PASS" ] || [ "$V_GRUB" != "PASS" ] || [ "$V_KERNEL" != "PASS" ] || [ "$V_USER" != "PASS" ] || [ "$V_SERVICES" != "PASS" ] || { [ "$ENCRYPT_DISK" -eq 1 ] && [ "$V_CRYPT" != "PASS" ]; }; then
	printf "${RED}${BOLD}Verification failed. Aborting installation.${RESET}\n" >&2
	exit 1
fi

printf "${GREEN}${BOLD}All post-installation verification checks passed.${RESET}\n"
if [ "$REINSTALL" -eq 1 ]; then
	RS_SWAPPED=0   # it stays
	printf "  Your files are in place. The old system is kept as %s for 30 days.\n" "$RS_OLD"
fi

# Unmount cleanly
if [ "$IS_UEFI" -eq 1 ]; then
	umount "$TARGET_DIR/sys/firmware/efi/efivars" 2>/dev/null || true
	umount "$TARGET_DIR/boot/efi" 2>/dev/null || true
fi
if [ "$ENCRYPT_DISK" -eq 1 ]; then
	umount "$TARGET_DIR/boot" 2>/dev/null || true
fi
umount "$TARGET_DIR/sys"
umount "$TARGET_DIR/proc"
umount "$TARGET_DIR/dev"

if [ "$FS_TYPE" = "btrfs" ]; then
	umount "$TARGET_DIR/home"
	umount "$TARGET_DIR/.snapshots"
fi
umount "$TARGET_DIR"

if [ "$ENCRYPT_DISK" -eq 1 ]; then
	cryptsetup close toren_root 2>/dev/null || true
fi

cat <<EOF

${GREEN}╭──────────────────────────────────────────────────────────────╮
│            ✓ TOREN LINUX Successfully Installed!             │
│                                                              │
│   Toren Linux has been deployed to your storage drive.       │
│   The installer has been automatically deleted.              │
│   You can now safely reboot into your new installation.      │
╰──────────────────────────────────────────────────────────────╯${RESET}

EOF

# Run by the graphical installer (no terminal): it shows its own "Restart now"
# button, so never reboot from here while the user is still reading.
if [ ! -t 0 ]; then
	exit 0
fi

printf "Would you like to reboot into Toren Linux now? [Y/n]: "
read -r REBOOT_CHOICE || REBOOT_CHOICE="y"
[ -z "$REBOOT_CHOICE" ] && REBOOT_CHOICE="y"

case "$REBOOT_CHOICE" in
	[yY]|[yY][eE][sS])
		printf "\n${WHITE}Rebooting system...${RESET}\n"
		reboot
		;;
	*)
		printf "\n${DIM}Returning to live desktop environment. You may reboot anytime.${RESET}\n\n"
		printf "${WHITE}Press Enter to exit...${RESET}"
		read -r _ || true
		;;
esac
