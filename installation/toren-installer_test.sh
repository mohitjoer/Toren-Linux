#!/bin/sh
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
INSTALLER="$REPO_ROOT/installation/toren-installer.sh"

if [ ! -x "$INSTALLER" ]; then
	echo "toren-installer_test: installation/toren-installer.sh is not executable" >&2
	exit 1
fi

if ! sh -n "$INSTALLER"; then
	echo "toren-installer_test: shell syntax check failed on toren-installer.sh" >&2
	exit 1
fi

TMP_DIR=$(mktemp -d 2>/dev/null || echo "/tmp/toren-test.$$")
cleanup() {
	rm -rf "$TMP_DIR"
}
trap cleanup EXIT INT TERM

# Test 1: Dry run with encryption on (default or --encrypt)
OUT_ENCRYPT="$TMP_DIR/out_encrypt.txt"
PASS_FILE="$TMP_DIR/passphrase.txt"
printf "testpassphrase123\n" > "$PASS_FILE"

TOREN_LUKS_PASSPHRASE_FILE="$PASS_FILE" sh "$INSTALLER" --dry-run --encrypt /dev/sda <<'EOF' > "$OUT_ENCRYPT" 2>&1
1
test-host
test-user
userpass123
userpass123
Y
EOF

grep -Fq "LUKS2 (argon2id)" "$OUT_ENCRYPT" || {
	echo "toren-installer_test: missing LUKS2 in specification summary" >&2
	exit 1
}
grep -Fq "Format root partition with LUKS2 (argon2id, label TOREN_CRYPT)" "$OUT_ENCRYPT" || {
	echo "toren-installer_test: missing LUKS2 formatting step in dry-run summary" >&2
	exit 1
}
grep -Fq "Open LUKS container as /dev/mapper/toren_root" "$OUT_ENCRYPT" || {
	echo "toren-installer_test: missing /dev/mapper/toren_root step in dry-run summary" >&2
	exit 1
}
grep -Fq "Configure /etc/crypttab, dracut crypt module, fstab with persistent UUIDs, and GRUB rd.luks.uuid" "$OUT_ENCRYPT" || {
	echo "toren-installer_test: missing crypttab/dracut step in dry-run summary" >&2
	exit 1
}

# Test 2: Dry run with encryption disabled (--no-encrypt)
OUT_NO_ENCRYPT="$TMP_DIR/out_no_encrypt.txt"
sh "$INSTALLER" --dry-run --no-encrypt /dev/sda <<'EOF' > "$OUT_NO_ENCRYPT" 2>&1
1
test-host
test-user
userpass123
userpass123
Y
EOF

grep -Eq "Encryption:.*None" "$OUT_NO_ENCRYPT" || {
	echo "toren-installer_test: missing 'Encryption: None' in unencrypted specification summary" >&2
	exit 1
}
! sed -n '/DRY RUN SUMMARY:/,$p' "$OUT_NO_ENCRYPT" | grep -q "LUKS" || {
	echo "toren-installer_test: unexpected LUKS mention in unencrypted dry-run summary" >&2
	exit 1
}

# Test 3: Passphrase never leaks in dry-run output
if grep -q "testpassphrase123" "$OUT_ENCRYPT"; then
	echo "toren-installer_test: SECURITY LEAK: passphrase found in installer output!" >&2
	exit 1
fi

# Test 4: Unattended installation via --config answer file
CONFIG_FILE="$TMP_DIR/toren-answer.yaml"
cat >"$CONFIG_FILE" <<'EOF'
disk: /dev/sda
mode: wipe
filesystem: btrfs
encryption: yes
luks_password: secretunattendedpass123
hostname: unattended-host
username: unattended-user
password_hash: $6$rounds=4096$saltsalt$fakehashvalueforunattended123
timezone: UTC
locale: en_US.UTF-8
keyboard: us
EOF

OUT_CONFIG="$TMP_DIR/out_config.txt"
sh "$INSTALLER" --dry-run --config "$CONFIG_FILE" > "$OUT_CONFIG" 2>&1

grep -Fq "unattended-host" "$OUT_CONFIG" || {
	echo "toren-installer_test: missing unattended hostname in output" >&2
	exit 1
}
grep -Fq "unattended-user" "$OUT_CONFIG" || {
	echo "toren-installer_test: missing unattended user in output" >&2
	exit 1
}
if grep -q "secretunattendedpass123" "$OUT_CONFIG" || grep -q "fakehashvalueforunattended123" "$OUT_CONFIG"; then
	echo "toren-installer_test: SECURITY LEAK: unattended password or hash found in installer output!" >&2
	exit 1
fi

# The kernel question: the standard one unless the newest is asked for
grep -q 'Linux kernel:.*Standard' "$OUT_CONFIG" || {
	echo "toren-installer_test: the standard kernel is not the default" >&2
	exit 1
}
{ cat "$CONFIG_FILE"; echo 'kernel: newest'; } >"$TMP_DIR/newest.yaml"
sh "$INSTALLER" --dry-run --config "$TMP_DIR/newest.yaml" 2>&1 | grep -q 'Linux kernel:.*Newest' || {
	echo "toren-installer_test: kernel: newest is ignored" >&2
	exit 1
}
{ cat "$CONFIG_FILE"; echo 'kernel: nwest'; } >"$TMP_DIR/newest.yaml"
if sh "$INSTALLER" --dry-run --config "$TMP_DIR/newest.yaml" >/dev/null 2>&1; then
	echo "toren-installer_test: an unknown kernel is accepted" >&2
	exit 1
fi

# Test 5: Alongside / dual-boot installation (--alongside / --dual-boot)
OUT_ALONGSIDE="$TMP_DIR/out_alongside.txt"
sh "$INSTALLER" --dry-run --alongside --no-encrypt /dev/sda <<'EOF' > "$OUT_ALONGSIDE" 2>&1
1
dual-host
dual-user
dualpass123
dualpass123
Y
EOF

grep -Fq "Install Alongside" "$OUT_ALONGSIDE" || {
	echo "toren-installer_test: missing 'Install Alongside' in specification summary" >&2
	exit 1
}
grep -Fq "preserve existing partition table" "$OUT_ALONGSIDE" || {
	echo "toren-installer_test: missing partition table preservation in alongside dry-run" >&2
	exit 1
}
grep -Fq "os-prober enabled" "$OUT_ALONGSIDE" || {
	echo "toren-installer_test: missing os-prober enablement in alongside dry-run" >&2
	exit 1
}
grep -Fq "without overwriting fallback EFI/BOOT/BOOTX64.EFI" "$OUT_ALONGSIDE" || {
	echo "toren-installer_test: missing fallback bootloader preservation in alongside dry-run" >&2
	exit 1
}
! sed -n '/DRY RUN SUMMARY:/,$p' "$OUT_ALONGSIDE" | grep -q "Wipe" || {
	echo "toren-installer_test: unexpected wipe in alongside dry-run summary" >&2
	exit 1
}

# Passwords from the graphical installer arrive whole: spaces and quotes too.
ANSWERS="$TMP_DIR/answers.conf"
eval "$(sed -n '/^get_answer_val()/,/^}/p; /^get_answer_b64()/,/^}/p' "$INSTALLER")"
for secret in ' "it'"'"'s #1: ok" ' 'pä§s=中'; do
	printf 'password_b64: %s\n' "$(printf '%s' "$secret" | base64 | tr -d '\n')" >"$ANSWERS"
	if [ "$(get_answer_b64 password_b64 "$ANSWERS")" != "$secret" ]; then
		echo "toren-installer_test: a password was changed on its way to the installer" >&2
		exit 1
	fi
done

# Names that would leave no usable account are refused before anything happens,
# and a refusal ends the installer even while its input stays open.
for wrong in 'user: root' 'user: audio' 'user: Bad Name' 'hostname: -x-'; do
	printf 'disk: /dev/toren-none\nmode: wipe\nencryption: no\nfilesystem: btrfs\n%s\nhostname: box\nuser: someone\npassword: x\n' "$wrong" >"$ANSWERS"
	rc=0
	sleep 1 | timeout 10 sh "$INSTALLER" --dry-run --config "$ANSWERS" >"$TMP_DIR/refused" 2>&1 & pid=$!
	wait "$pid" || rc=$?
	grep -q 'Error:' "$TMP_DIR/refused" || {
		echo "toren-installer_test: '$wrong' was accepted" >&2
		exit 1
	}
done
grep -q 'if \[ -t 0 \]; then' "$INSTALLER" || {
	echo "toren-installer_test: a failed install would wait for a key nobody can press" >&2
	exit 1
}

# Every keyboard the window offers has a text console map.
if [ -d /usr/share/kbd/keymaps ]; then
	for map in $(sed -n 's/.*console_map=\([a-z0-9-]*\) .*/\1/p' "$INSTALLER"); do
		find /usr/share/kbd/keymaps -name "$map.map*" | grep -q . || {
			echo "toren-installer_test: there is no console keymap '$map'" >&2
			exit 1
		}
	done
fi

# The snapshot GRUB snippet is installed before the first grub-mkconfig, so
# the installed system's first grub.cfg already carries it.
snippet_line=$(grep -n '40_toren_snapshots' "$REPO_ROOT/installation/toren-installer.sh" | head -n1 | cut -d: -f1)
mkconfig_line=$(grep -n 'grub-mkconfig -o' "$REPO_ROOT/installation/toren-installer.sh" | head -n1 | cut -d: -f1)
if [ -z "$snippet_line" ] || [ -z "$mkconfig_line" ] || [ "$snippet_line" -gt "$mkconfig_line" ]; then
	echo "toren-installer_test: 40_toren_snapshots is not installed before grub-mkconfig" >&2
	exit 1
fi

# Unencrypted installs enable greetd's Quickshell greeter and quit Plymouth on
# boot.
grep -Fq 'etc/greetd/config.toml' "$INSTALLER" || {
	echo "toren-installer_test: missing greetd configuration installation" >&2
	exit 1
}
grep -Fq 'etc/runit/runsvdir/default/greetd' "$INSTALLER" || {
	echo "toren-installer_test: missing greetd runit service enablement" >&2
	exit 1
}
grep -Fq 'etc/sudoers.d/zz-toren-greeter' "$INSTALLER" || {
	echo "toren-installer_test: missing greeter sudoers drop-in installation" >&2
	exit 1
}
for part in 'usr/share/toren/greeter/shell.qml' \
	'usr/share/toren/session/toren-greeter' \
	'usr/share/toren/session/toren-session' \
	'runit/runsvdir/default/sddm'; do
	grep -Fq "$part" "$INSTALLER" || {
		echo "toren-installer_test: missing login stack piece $part" >&2
		exit 1
	}
done
grep -Fq 'plymouth --quit' "$INSTALLER" || {
	echo "toren-installer_test: missing Plymouth quit on installed system" >&2
	exit 1
}

# greetd handles graphical login for both encrypted (one-shot
# [initial_session]) and unencrypted installs, leaving tty1 free of terminal
# flashes while rc.shutdown shows Plymouth during reboot/poweroff.
grep -Fq '[initial_session]' "$INSTALLER" || {
	echo "toren-installer_test: missing greetd initial_session for encrypted installs" >&2
	exit 1
}
grep -Fq 'toren-session' "$INSTALLER" || {
	echo "toren-installer_test: missing toren-session initial command" >&2
	exit 1
}
grep -Fq 'plymouth --quit --retain-splash' "$INSTALLER" || {
	echo "toren-installer_test: missing --retain-splash Plymouth handoff" >&2
	exit 1
}
if grep -Eq 'rm .*renderers/drm\.so' "$INSTALLER" "$(dirname "$INSTALLER")/build-iso-void.sh"; then
	echo "toren-installer_test: deleting Plymouth's drm.so leaves console text on screen at shutdown" >&2
	exit 1
fi
grep -Fq 'etc/rc.shutdown' "$INSTALLER" || {
	echo "toren-installer_test: missing Plymouth shutdown splash in rc.shutdown" >&2
	exit 1
}
grep -Fq 'deploy_rootfs_btrfs_image' "$INSTALLER" || {
	echo "toren-installer_test: missing prebuilt Btrfs image fast path" >&2
	exit 1
}
grep -Fq 'btrfs filesystem resize max' "$INSTALLER" || {
	echo "toren-installer_test: missing btrfs filesystem resize max in prebuilt fast path" >&2
	exit 1
}
grep -Fq 'btrfstune' "$INSTALLER" || {
	echo "toren-installer_test: missing UUID randomization in prebuilt fast path" >&2
	exit 1
}

# Reinstall, keep my files: a wrong mode is refused and never means "erase", and
# the live session's accounts leave no trace in the new system's files.
again=$(mktemp -d)
printf 'mode: reinstal\ndisk: /dev/null\n' >"$again/answers"
if sh "$INSTALLER" --dry-run --config "$again/answers" </dev/null >"$again/out" 2>&1; then
	echo "toren-installer_test: an unknown mode was accepted" >&2
	exit 1
fi
mkdir -p "$again/etc"
printf 'root:x:0:0::/root:/bin/sh\nanon:x:1000:1000::/home/anon:/bin/sh\nanon2:x:1001:1001::/h:/bin/sh\n' >"$again/etc/passwd"
printf 'wheel:x:10:anon,anon2\naudio:x:12:anon\nanon:x:1000:\n' >"$again/etc/group"
(
	TARGET_DIR=$again
	eval "$(sed -n '/^forget_account() {/,/^}/p' "$INSTALLER")"
	forget_account anon
)
[ "$(cut -d: -f1 "$again/etc/passwd" | tr '\n' ' ')" = "root anon2 " ] &&
	[ "$(tr '\n' ' ' <"$again/etc/group")" = "wheel:x:10:anon2 audio:x:12: " ] || {
	echo "toren-installer_test: forget_account left something, or took too much" >&2
	cat "$again/etc/passwd" "$again/etc/group" >&2
	exit 1
}
rm -rf "$again"

# Nobody is put in a group that reads every key typed or is root by another name
if grep -nE '(-G|-aG) [^ ]*(input|docker)' "$INSTALLER" "$(dirname "$INSTALLER")/build-iso-void.sh"; then
	echo "toren-installer_test: an account is put in the input or docker group" >&2
	exit 1
fi

# Accounts leave both groups on an update; docker stays where its service is on
MIGRATION=$(dirname "$INSTALLER")/../migrations/system/1798379600.sh
groups=$(mktemp -d)
mkdir -p "$groups/bin" "$groups/etc/runit/runsvdir/default"
printf '#!/bin/sh\necho "$*" >>"%s/calls"\n' "$groups" >"$groups/bin/gpasswd"
chmod +x "$groups/bin/gpasswd"
printf 'root:x:0:0::/root:/bin/sh\n_svc:x:300:300::/:/bin/false\nana:x:1000:1000::/home/ana:/bin/zsh\nben:x:1001:1001::/home/ben:/bin/zsh\n' >"$groups/etc/passwd"
printf 'wheel:x:10:ana\ninput:x:24:_svc,ana,ben\ndocker:x:999:ana\n' >"$groups/etc/group"
left() {
	: >"$groups/calls"
	ROOT=$groups PATH="$groups/bin:$PATH" sh "$MIGRATION" >/dev/null
	sed "s|-Q $groups -d ||" "$groups/calls" | tr '\n' ' '
}
all=$(left)
ln -s /etc/sv/docker "$groups/etc/runit/runsvdir/default/docker"
kept=$(left)
rm -rf "$groups"
[ "$all" = "ana input ben input ana docker " ] && [ "$kept" = "ana input ben input " ] || {
	echo "toren-installer_test: wrong groups were left: '$all' and '$kept'" >&2
	exit 1
}

echo "toren-installer_test: ok"
