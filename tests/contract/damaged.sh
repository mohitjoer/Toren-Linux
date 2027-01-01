#!/bin/sh
# A settings file with a comma left out: what is in it must still be somewhere after
# Settings, and the desktop, changed a setting. In the sandbox of load.sh.
root=$(cd "$(dirname "$0")/../.." && pwd)
command -v quickshell >/dev/null || { echo "damaged: skip, no quickshell"; exit 0; }
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
sh "$root/tests/contract/stand-ins.sh" "$t/bin"
bad='{"bar": {"thickness": 40} "mine": "keep me"}'
cp -r "$root/shell" "$t/hub"
# only the settings file's reader: the rest of the desktop needs a screen
mkdir -p "$t/desktop/modules/common/functions"
cp "$root/shell-desktop/modules/common/Config.qml" "$t/desktop/modules/common/"
echo 'import QtQuick; QtObject {}' >"$t/desktop/modules/common/functions/Empty.qml"
cat >"$t/desktop/modules/common/Directories.qml" <<'END'
pragma Singleton
import Quickshell
Singleton { property string shellConfigPath: Quickshell.env("XDG_CONFIG_HOME") + "/toren/desktop/config.json" }
END
cat >"$t/hub/shell.qml" <<'END'
import QtQuick
import Quickshell
import "hub"
ShellRoot {
    DesktopStore { id: s }
    Timer { interval: 700; running: true; onTriggered: { console.log("SAID " + s.failure); s.edit("bar.thickness", 45); } }
    Timer { interval: 1800; running: true; onTriggered: { console.log("AFTER " + s.failure); Qt.quit(); } }
}
END
cat >"$t/desktop/shell.qml" <<'END'
import QtQuick
import Quickshell
import qs.modules.common
ShellRoot {
    Timer { interval: 700; running: Config.ready; onTriggered: Config.setNestedValue("bar.thickness", "45") }
    Timer { interval: 1800; running: true; onTriggered: Qt.quit() }
}
END
copy=config.json.damaged-$(printf '%s' "$bad" | md5sum | cut -c1-8)
# run TREE NAME TEXT [shut]: starts it on a file with TEXT; shut: no copy can be made
run() {
	h=$t/home-$2 c=$t/home-$2/c/toren/desktop
	mkdir -p "$c" && mkdir -m 700 "$h/run"
	[ -z "$3" ] || printf '%s' "$3" >"$c/config.json"
	# a folder in the place of the copy: root, on GitHub, can write anywhere else
	[ -z "$4" ] || mkdir "$c/$copy"
	env -i PATH="$t/bin:$PATH" LANG=C.UTF-8 HOME="$h" XDG_RUNTIME_DIR="$h/run" XDG_CONFIG_HOME="$h/c" \
		XDG_CACHE_HOME="$h/k" XDG_STATE_HOME="$h/s" XDG_DATA_HOME="$h/d" QT_QPA_PLATFORM=offscreen \
		timeout -k 2 10 quickshell -p "$t/$1" >"$h/log" 2>&1
}
changed() { grep -Eq '"thickness": *45' "$c/config.json"; }
fail() { echo "damaged: $1"; cat "$h/log"; ls -la "$c"; cat "$c/config.json"; exit 1; }
for tree in hub desktop; do
	run $tree $tree-bad "$bad"
	[ "$(cat "$c/$copy")" = "$bad" ] || fail "$tree lost the damaged text"
	changed || fail "$tree did not write the change"
	run $tree $tree-good '{"bar": {"thickness": 40}, "mine": "keep me"}'
	ls "$c" | grep -q damaged && fail "$tree copied a good file"
	changed || fail "$tree did not write to a good file"
	run $tree $tree-new ''
	ls "$c" | grep -q damaged && fail "$tree copied a new file"
	# no copy, no change
	run $tree $tree-shut "$bad" shut
	[ "$(cat "$c/config.json")" = "$bad" ] || fail "$tree wrote over a file it could not copy"
done
grep -q 'SAID config.json is damaged' "$t/home-hub-bad/log" || { h=$t/home-hub-bad; fail "Settings said nothing"; }
echo "damaged: ok"
