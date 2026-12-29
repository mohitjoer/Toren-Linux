#!/bin/sh
set -e

# Unit test for Toren Linux systemctl and journalctl compatibility bridge
SCRIPT_DIR="$(cd "$(dirname "$0")/../../../.." && pwd)"
SYSTEMCTL="$SCRIPT_DIR/system/helpers/systemctl"
JOURNALCTL="$SCRIPT_DIR/system/helpers/journalctl"

echo "=== Testing systemctl --version ==="
OUT="$("$SYSTEMCTL" --version)"
echo "$OUT" | grep -q "systemd" || (echo "FAIL: --version did not output systemd" && exit 1)

echo "=== Testing systemctl daemon-reload ==="
"$SYSTEMCTL" daemon-reload

echo "=== Testing .service file generation ==="
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

TEST_SVC_FILE="$TMP_DIR/sample-ollama.service"
cat >"$TEST_SVC_FILE" <<'EOF'
[Unit]
Description=Ollama Service

[Service]
ExecStart=/usr/local/bin/ollama serve
User=ollama
Group=ollama
WorkingDirectory=/var/lib/ollama
Environment="OLLAMA_HOST=0.0.0.0:11434"
Restart=always
EOF

# Override paths using subshell environment
(
    # Mock systemd unit discovery path
    mkdir -p "$TMP_DIR/etc/systemd/system" "$TMP_DIR/etc/sv" "$TMP_DIR/var/service"
    cp "$TEST_SVC_FILE" "$TMP_DIR/etc/systemd/system/ollama.service"

    # Replace /etc/systemd and /etc/sv targets inside isolated test run
    sed -e "s|/etc/systemd/system|$TMP_DIR/etc/systemd/system|g" \
        -e "s|/etc/sv|$TMP_DIR/etc/sv|g" \
        -e "s|/var/service|$TMP_DIR/var/service|g" \
        "$SYSTEMCTL" > "$TMP_DIR/test-systemctl"
    chmod +x "$TMP_DIR/test-systemctl"

    "$TMP_DIR/test-systemctl" enable ollama.service

    # Verify runit files were created
    test -f "$TMP_DIR/etc/sv/ollama/run"
    test -x "$TMP_DIR/etc/sv/ollama/run"
    test -f "$TMP_DIR/etc/sv/ollama/log/run"
    test -L "$TMP_DIR/var/service/ollama"

    grep -q "/usr/local/bin/ollama serve" "$TMP_DIR/etc/sv/ollama/run"
    grep -q "export OLLAMA_HOST='0.0.0.0:11434'" "$TMP_DIR/etc/sv/ollama/run"
    grep -q "svlogd -tt /var/log/ollama" "$TMP_DIR/etc/sv/ollama/log/run"

    # Enabled again, the link must not land inside the service
    "$TMP_DIR/test-systemctl" enable ollama.service
    test ! -e "$TMP_DIR/etc/sv/ollama/ollama"

    # Several units; systemd's name for a service that Void names otherwise
    mkdir -p "$TMP_DIR/etc/sv/bluetoothd"
    "$TMP_DIR/test-systemctl" enable bluetooth.service ollama
    test -L "$TMP_DIR/var/service/bluetoothd"
    if "$TMP_DIR/test-systemctl" enable ollama not-there; then exit 1; fi
    MORE=-s "$TMP_DIR/test-systemctl" enable ollama.service ollama.socket
    "$TMP_DIR/test-systemctl" unmask ollama
    "$TMP_DIR/test-systemctl" reenable ollama

    # Power commands go to loginctl; what is not known must not look done
    mkdir -p "$TMP_DIR/bin"
    printf '#!/bin/sh\necho "loginctl $*"\n' >"$TMP_DIR/bin/loginctl"
    printf '#!/bin/sh\necho "sv $*"\n' >"$TMP_DIR/bin/sv"
    chmod +x "$TMP_DIR/bin/loginctl" "$TMP_DIR/bin/sv"
    PATH="$TMP_DIR/bin:$PATH"
    test "$("$TMP_DIR/test-systemctl" suspend)" = "loginctl suspend"
    test "$("$TMP_DIR/test-systemctl" reboot --firmware-setup)" = "loginctl reboot --firmware-setup"
    "$TMP_DIR/test-systemctl" suspend --help | grep -q "Supported commands"
    for wrong in "mask ollama" list-units "--user enable ollama" "--user stop not-there"; do
        # shellcheck disable=SC2086
        if HOME="$TMP_DIR" XDG_CONFIG_HOME="" "$TMP_DIR/test-systemctl" $wrong; then
            echo "FAIL: systemctl $wrong looked as if it worked"
            exit 1
        fi
    done
    mkdir -p "$TMP_DIR/.config/service/quickshell"
    test "$(HOME="$TMP_DIR" XDG_CONFIG_HOME="" "$TMP_DIR/test-systemctl" --user restart toren-shell.service)" = "sv restart $TMP_DIR/.config/service/quickshell"

    # Test disable
    "$TMP_DIR/test-systemctl" disable ollama
    test ! -L "$TMP_DIR/var/service/ollama"
)

echo "=== Testing journalctl --help ==="
"$JOURNALCTL" --help | grep -q "journalctl"

echo "PASS: systemctl bridge test ok"
