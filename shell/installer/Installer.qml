pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import "../hub" as HubUi

Rectangle {
    id: root

    color: Tokens.paper
    focus: true

    // ── wizard state ────────────────────────────────────────────────────────
    readonly property var steps: [
        { "key": "region",   "title": I18n.tr("Welcome & Region"),  "desc": I18n.tr("Connect to a network and choose your language and keyboard layout.") },
        { "key": "timezone", "title": I18n.tr("Timezone & Format"), "desc": I18n.tr("Select your timezone on the map and set your time and date formats.") },
        { "key": "storage",  "title": I18n.tr("Disk & Storage"),    "desc": I18n.tr("Select the target drive, filesystem, and optional encryption.") },
        { "key": "kernel",   "title": I18n.tr("Linux Kernel"),      "desc": I18n.tr("Choose the core of the system. You can change it later in Settings.") },
        { "key": "account",  "title": I18n.tr("Your Account"),      "desc": I18n.tr("Create your user account and name this computer.") },
        { "key": "review",   "title": I18n.tr("Review & Install"),  "desc": I18n.tr("Confirm your choices before writing to disk.") },
        { "key": "install",  "title": I18n.tr("Installing"),        "desc": I18n.tr("Installing Toren Linux onto your drive.") }
    ]
    readonly property int reviewStep: 5
    readonly property int installStep: 6
    property int step: 0
    property bool hello: true          // the opening page, before the first step
    property bool showLog: false
    property bool showSecrets: false   // passwords readable, on this page only
    property bool capsLock: false
    onStepChanged: { showSecrets = false; if (step === installStep) logNote = ""; askKernels(); if (step === 4 || step === reviewStep) fetchKernel(); }

    // Only a laptop's own battery counts, and only while it runs down: a mouse
    // has a battery too, and a full one that is plugged in reports "Not charging".
    property int batteryLeft: -1       // percent while on battery, else -1
    readonly property string batteryText: I18n.tr("Running on battery (%1%). Plug in the charger: if the power goes out during the install, the drive is left unusable.").arg(batteryLeft)
    Timer {
        interval: 3000
        repeat: true
        triggeredOnStart: true
        running: !root.hello && root.step >= root.reviewStep && !root.installDone
        onTriggered: batteryProc.running = true
    }
    Process {
        id: batteryProc
        command: ["sh", "-c", [
            'for d in /sys/class/power_supply/*; do',
            '  [ "$(cat "$d/type" 2>/dev/null)" = Battery ] || continue',
            '  [ "$(cat "$d/scope" 2>/dev/null)" = Device ] && continue',
            '  [ "$(cat "$d/status" 2>/dev/null)" = Discharging ] || continue',
            '  cat "$d/capacity" 2>/dev/null && exit 0',
            'done',
            'echo -1'
        ].join("\n")]
        stdout: StdioCollector { onStreamFinished: { var n = parseInt(this.text); root.batteryLeft = isNaN(n) ? -1 : n; } }
    }

    // The live system forgets everything at restart, so the log goes to another
    // USB stick when there is one. Never to the drive being installed on, the
    // stick Toren runs from, or a drive inside the computer.
    property string logNote: ""
    function saveLog() {
        logNote = I18n.tr("Saving...");
        logProc.environment = { "TOREN_LOG": installLog.slice(-100000) };
        logProc.command = ["sh", "-c", [
            'name="toren-install-$(date +%Y%m%d-%H%M%S).txt"',
            'disk_of() { lsblk -rspno NAME,TYPE "$1" 2>/dev/null | awk \'$2 == "disk" { print $1; exit }\'; }',
            'live=$(findmnt -no SOURCE /run/initramfs/live 2>/dev/null | head -n1)',
            '[ -n "$live" ] || live=$(blkid -L TOREN_LIVE 2>/dev/null | head -n1)',
            '[ -z "$live" ] || live=$(disk_of "$live")',
            'write() {',
            '  { echo "Toren install log, $(date)"; [ -d /sys/firmware/efi ] && echo "Boot: UEFI" || echo "Boot: BIOS"',
            '    uname -r; lsblk -o NAME,SIZE,TYPE,FSTYPE,TRAN,MODEL; echo; printf "%s\\n" "$TOREN_LOG"; } >"$1/$name" 2>/dev/null',
            '}',
            'for part in $(lsblk -rpno NAME); do',
            '  case "$(lsblk -dno FSTYPE "$part" 2>/dev/null)" in vfat | exfat | ntfs | ext4 | btrfs) ;; *) continue ;; esac',
            '  disk=$(disk_of "$part")',
            '  { [ -n "$disk" ] && [ "$disk" != "$1" ] && [ "$disk" != "$live" ]; } || continue',
            '  [ "$(lsblk -dno TRAN "$disk" 2>/dev/null)" = usb ] || continue',
            '  at=$(lsblk -dno MOUNTPOINT "$part" 2>/dev/null); mine=0',
            '  if [ -z "$at" ]; then',
            '    udisksctl mount --no-user-interaction -b "$part" >/dev/null 2>&1 || continue',
            '    mine=1; at=$(lsblk -dno MOUNTPOINT "$part" 2>/dev/null)',
            '  fi',
            '  rc=0; { [ -n "$at" ] && write "$at" && sync "$at/$name"; } || rc=1',
            '  [ "$mine" = 0 ] || udisksctl unmount --no-user-interaction -b "$part" >/dev/null 2>&1',
            '  [ "$rc" = 0 ] && { echo "usb $name"; exit 0; }',
            'done',
            'write "$HOME" && echo "home $HOME/$name"'
        ].join("\n"), "toren-installer-ui", selectedDisk];
        logProc.running = true;
    }
    Process {
        id: logProc
        stdout: StdioCollector {
            onStreamFinished: {
                var out = this.text.trim(), file = out.slice(out.indexOf(" ") + 1);
                root.logNote = out.indexOf("usb ") === 0 ? I18n.tr("Saved to the USB stick as %1.").arg(file)
                    : out.indexOf("home ") === 0 ? I18n.tr("Saved as %1, but a restart deletes it. Plug in another USB stick and save again to keep it.").arg(file)
                    : I18n.tr("Could not save the log. Use Copy instead.");
            }
        }
    }
    readonly property color glass: Qt.alpha(Tokens.paper, 0.55)
    readonly property color glassLit: Qt.alpha(Tokens.ink, 0.10)
    readonly property color edge: Qt.alpha(Tokens.ink, 0.16)
    readonly property var selectedInfo: {
        for (var i = 0; i < disks.length; i++)
            if (disks[i].path === selectedDisk) return disks[i];
        return null;
    }
    // "/dev/nvme0n1 (WD SN740, 512.1 GB)": the name alone is easy to misread
    readonly property string selectedDiskText: selectedInfo
        ? selectedDisk + " (" + selectedInfo.model + ", " + selectedInfo.sizeText + ")" : selectedDisk

    // Region
    readonly property var locales: [
        { "code": "en_US.UTF-8", "label": "English (US)" },
        { "code": "en_GB.UTF-8", "label": "English (UK)" },
        { "code": "de_DE.UTF-8", "label": "Deutsch" },
        { "code": "fr_FR.UTF-8", "label": "Fran\u00e7ais" },
        { "code": "en_IN.UTF-8", "label": "English (India)" },
        { "code": "es_ES.UTF-8", "label": "Espa\u00f1ol" },
        { "code": "es_MX.UTF-8", "label": "Espa\u00f1ol (M\u00e9xico)" },
        { "code": "it_IT.UTF-8", "label": "Italiano" },
        { "code": "pt_BR.UTF-8", "label": "Portugu\u00eas (Brasil)" },
        { "code": "pt_PT.UTF-8", "label": "Portugu\u00eas" },
        { "code": "nl_NL.UTF-8", "label": "Nederlands" },
        { "code": "pl_PL.UTF-8", "label": "Polski" },
        { "code": "sv_SE.UTF-8", "label": "Svenska" },
        { "code": "tr_TR.UTF-8", "label": "T\u00fcrk\u00e7e" },
        { "code": "ru_RU.UTF-8", "label": "\u0420\u0443\u0441\u0441\u043a\u0438\u0439" },
        { "code": "uk_UA.UTF-8", "label": "\u0423\u043a\u0440\u0430\u0457\u043d\u0441\u044c\u043a\u0430" },
        { "code": "ja_JP.UTF-8", "label": "\u65e5\u672c\u8a9e" },
        { "code": "ko_KR.UTF-8", "label": "\ud55c\uad6d\uc5b4" },
        { "code": "zh_CN.UTF-8", "label": "\u7b80\u4f53\u4e2d\u6587" }
    ]
    // XKB layout names (what the desktop uses); the installer translates the few
    // the text console names differently.
    readonly property var keymaps: [
        { "code": "us", "label": "English (US)" }, { "code": "gb", "label": "English (UK)" },
        { "code": "in", "label": "India" }, { "code": "de", "label": "German" },
        { "code": "fr", "label": "French" }, { "code": "es", "label": "Spanish" },
        { "code": "latam", "label": "Latin American" }, { "code": "it", "label": "Italian" },
        { "code": "pt", "label": "Portuguese" }, { "code": "br", "label": "Brazilian" },
        { "code": "nl", "label": "Dutch" }, { "code": "be", "label": "Belgian" },
        { "code": "ch", "label": "Swiss" }, { "code": "se", "label": "Swedish" },
        { "code": "no", "label": "Norwegian" }, { "code": "dk", "label": "Danish" },
        { "code": "fi", "label": "Finnish" }, { "code": "pl", "label": "Polish" },
        { "code": "cz", "label": "Czech" }, { "code": "hu", "label": "Hungarian" },
        { "code": "tr", "label": "Turkish" }, { "code": "ru", "label": "Russian" },
        { "code": "ua", "label": "Ukrainian" }, { "code": "gr", "label": "Greek" },
        { "code": "jp", "label": "Japanese" }, { "code": "kr", "label": "Korean" },
        { "code": "ca", "label": "Canadian French" }
    ]
    property string locale: "en_US.UTF-8"
    property string keymap: "us"
    property string timezone: "UTC"
    // Detected from the network (ipwho.is, the service the desktop's weather
    // already uses for "auto"), and only used while the user has not picked one.
    property string detectedTimezone: ""
    property bool timezoneTouched: false
    function setTimezone(z) { root.timezone = z; root.timezoneTouched = true; }
    function detectTimezone() { tzDetectProc.running = false; tzDetectProc.running = true; }

    // Time & date format (written to ~/.config/toren/desktop/config.json on install)
    readonly property var timeFormats: [
        { "code": "24h", "label": I18n.tr("24-hour (14:30)"),   "qt": "hh:mm" },
        { "code": "12h", "label": I18n.tr("12-hour (2:30 PM)"), "qt": "h:mm ap" }
    ]
    readonly property var dateFormats: [
        { "code": "dmy", "label": "DD/MM/YYYY", "qt": "ddd, dd/MM/yyyy" },
        { "code": "mdy", "label": "MM/DD/YYYY", "qt": "ddd, MM/dd/yyyy" },
        { "code": "ymd", "label": "YYYY-MM-DD", "qt": "ddd, yyyy-MM-dd" }
    ]
    property string timeFormat: "24h"
    property string dateFormat: "dmy"
    function formatLabel(list, code) {
        for (var i = 0; i < list.length; i++)
            if (list[i].code === code) return list[i].label;
        return code;
    }
    function formatPreview() {
        var now = new Date();
        var tFmt = timeFormat === "12h" ? "h:mm ap" : "hh:mm";
        var dFmt = dateFormat === "mdy" ? "ddd, MM/dd/yyyy"
                 : (dateFormat === "ymd" ? "ddd, yyyy-MM-dd" : "ddd, dd/MM/yyyy");
        return Qt.formatDate(now, dFmt) + "  \u00b7  " + Qt.formatTime(now, tFmt);
    }

    // Network: an install works offline, but updates, the mirror choice and the
    // time zone guess need a connection, so the first page offers Wi-Fi.
    property bool online: false
    property var wifiList: []
    property string wifiSsid: ""
    property string wifiPass: ""
    property string wifiStatus: ""
    function refreshNetwork() { netStateProc.running = false; netStateProc.running = true; }
    function scanWifi() { wifiScanProc.running = false; wifiScanProc.running = true; }
    function connectWifi() {
        if (!root.wifiSsid) return;
        root.wifiStatus = I18n.tr("Connecting to %1...").arg(root.wifiSsid);
        wifiConnectProc.command = root.wifiPass.length > 0
            ? ["nmcli", "device", "wifi", "connect", root.wifiSsid, "password", root.wifiPass]
            : ["nmcli", "device", "wifi", "connect", root.wifiSsid];
        wifiConnectProc.running = true;
    }

    // Linux kernel. The standard one is on the install medium, the newest one is
    // downloaded, so without a connection there is only the standard one.
    property string kernelChoice: "standard"   // "standard" | "newest"
    readonly property bool newestKernel: kernelChoice === "newest" && online
    property var kernelSeries: ["", ""]        // ["6.18", "7.3"], as far as known
    function askKernels() { if (step === 3 && !kernelProc.running && (kernelSeries[0] === "" || (online && kernelSeries[1] === ""))) kernelProc.running = true; }
    onOnlineChanged: askKernels()
    Process {
        id: kernelProc
        command: ["sh", "-c", [
            'series() { sed -n "s/^linux\\([0-9][0-9.]*\\)[>=].*/\\1/p" | head -n1; }',
            'echo "standard $(xbps-query -p run_depends linux 2>/dev/null | series)"',
            '[ "$1" = 1 ] && echo "newest $(timeout 40 xbps-query -M -i --repository=https://repo-default.voidlinux.org/current -p run_depends linux-mainline 2>/dev/null | series)"',
            'true'
        ].join("\n"), "sh", root.online ? "1" : "0"]
        stdout: StdioCollector {
            onStreamFinished: {
                var got = ["", root.kernelSeries[1]];
                this.text.split("\n").forEach(function (l) {
                    var w = l.split(" ");
                    if (w[1]) got[w[0] === "newest" ? 1 : 0] = w[1];
                });
                root.kernelSeries = got;
            }
        }
    }
    // Downloaded into memory while the other questions are answered. The
    // installer waits for it, or downloads what is missing itself.
    function fetchKernel() { if (newestKernel && !kernelFetch.running) kernelFetch.running = true; }
    Process {
        id: kernelFetch
        command: ["sudo", "-n", "toren-installer", "--fetch-kernel"]
    }
    function kernelName(newest) {
        const v = root.kernelSeries[newest ? 1 : 0];
        return (newest ? I18n.tr("Newest") : I18n.tr("Standard")) + (v ? " \u00b7 Linux " + v : "");
    }

    // Storage
    property var disks: []
    property string liveDisk: ""               // the USB stick the live system booted from
    property bool disksLoading: true
    property string diskError: ""
    property string selectedDisk: ""
    property string installMode: "wipe"        // "wipe" | "alongside" | "reinstall"
    // Alongside needs UEFI (the installer refuses it under Legacy BIOS), so the
    // choice is offered only when this live session booted in UEFI mode.
    property bool isUefi: true

    // What is on the selected disk (toren-installer --probe): other systems,
    // the largest free gap, and the partitions that could make room.
    property var probe: null
    property bool probing: false
    property string shrinkPart: ""        // the partition to shrink, or "" for free space
    property real shrinkTorenMiB: 0       // how much of it goes to Toren
    readonly property var shrinkInfo: {
        if (!probe || !probe.partitions) return null;
        for (var i = 0; i < probe.partitions.length; i++)
            if (probe.partitions[i].device === shrinkPart) return probe.partitions[i];
        return null;
    }
    readonly property var shrinkable: (probe && probe.partitions) ? probe.partitions.filter(function (p) { return p.shrinkable; }) : []
    function gib(mib) { return (mib / 1024).toFixed(mib >= 102400 ? 0 : 1) + " GB"; }
    function runProbe() {
        probeProc.running = false;
        root.probing = false;
        root.probe = null;
        root.shrinkPart = "";
        if (root.selectedDisk === "" || root.installMode !== "alongside") return;
        root.probing = true;
        probeProc.disk = root.selectedDisk;
        probeProc.command = ["sh", "-c", [
            'BIN=/usr/bin/toren-installer',
            '[ -x "$BIN" ] || BIN=/usr/share/toren/installation/toren-installer.sh',
            'if [ "$(id -u)" = 0 ]; then exec "$BIN" --probe "$1"',
            'elif sudo -n true 2>/dev/null; then exec sudo "$BIN" --probe "$1"',
            'else exec pkexec "$BIN" --probe "$1"; fi'
        ].join("\n"), "toren-installer-ui", root.selectedDisk];
        probeProc.running = true;
    }
    onSelectedDiskChanged: { runProbe(); oldToren = null; Qt.callLater(lookAgain); }
    onInstallModeChanged: { runProbe(); oldToren = null; Qt.callLater(lookAgain); }
    // Later, because torenPart and reinstalling follow these two and are not
    // updated yet while their handlers run
    function lookAgain() {
        if (reinstalling && torenPart === "") installMode = "wipe";
        inspectToren();
    }

    // A Toren that is already there can be replaced without its files: the
    // installer names its partitions, so they are found without opening them.
    readonly property bool reinstalling: installMode === "reinstall"
    property var torens: []               // [{ part, disk, encrypted, size, others }]
    property string pickedToren: ""       // when a drive holds more than one
    readonly property var torenHere: torens.find(t => t.disk === selectedDisk && t.part === pickedToren) || torens.find(t => t.disk === selectedDisk) || null
    function gb(bytes) { return (bytes / 1e9).toFixed(1) + " GB"; }
    function diskName(path) {
        var d = disks.find(x => x.path === path);
        return d && d.model ? d.model : path;
    }
    function pickToren(t) {
        pickedToren = t.part;
        selectedDisk = t.disk;
        installMode = "reinstall";
    }
    // The other systems and files on that drive, which stay as they are
    readonly property string leftAlone: torenHere ? torenHere.others.map(o => o.part + " (" + gb(o.size) + (o.fs ? ", " + o.fs : "") + ")").join(", ") : ""
    onTorenPartChanged: { oldToren = null; Qt.callLater(lookAgain); }
    readonly property string torenPart: torenHere ? torenHere.part : ""
    property var oldToren: null           // what toren-installer --inspect-toren says
    property bool inspecting: false
    property string oldPass: ""
    property bool keepApps: true
    property var skippedApps: []
    readonly property bool oldReady: !!oldToren && !oldToren.error && oldToren.users.length > 0 && oldToren.freeMiB >= oldToren.needMiB
    readonly property var keptApps: oldReady && keepApps ? oldToren.apps.filter(a => skippedApps.indexOf(a) < 0) : []
    function toggleApp(name) {
        skippedApps = skippedApps.indexOf(name) >= 0 ? skippedApps.filter(a => a !== name) : skippedApps.concat([name]);
    }
    function startReinstall() {
        if (torens.length === 0) return;
        pickToren(torenHere || torens[0]);
        hello = false;
        step = 2;
    }
    onOldPassChanged: if (oldToren) oldToren = null
    function inspectToren() {
        inspectProc.running = false;
        inspecting = false;
        oldToren = null;
        skippedApps = [];
        if (!reinstalling || torenPart === "" || (torenHere.encrypted && oldPass === "")) return;
        inspecting = true;
        inspectProc.part = torenPart;
        inspectProc.environment = { "TOREN_OLD_PASS": oldPass };
        inspectProc.command = ["sh", "-c", [
            'pass=$TOREN_OLD_PASS; unset TOREN_OLD_PASS',
            'BIN=/usr/bin/toren-installer',
            '[ -x "$BIN" ] || BIN=/usr/share/toren/installation/toren-installer.sh',
            'if [ "$(id -u)" = 0 ]; then printf %s "$pass" | "$BIN" --inspect-toren "$1"',
            'elif sudo -n true 2>/dev/null; then printf %s "$pass" | sudo "$BIN" --inspect-toren "$1"',
            'else printf %s "$pass" | pkexec "$BIN" --inspect-toren "$1"; fi'
        ].join("\n"), "toren-installer-ui", torenPart];
        inspectProc.running = true;
    }
    Process {
        id: inspectProc
        property string part: ""
        stdout: StdioCollector { id: inspectOut }
        onExited: (code) => {
            if (running || part !== root.torenPart || !root.reinstalling) return;
            root.inspecting = false;
            try { root.oldToren = JSON.parse(inspectOut.text); }
            catch (e) { root.oldToren = { "error": I18n.tr("Could not read the old system (%1)").arg(code) }; }
        }
    }
    Process {
        id: findProc
        command: ["lsblk", "-Jbpo", "NAME,TYPE,FSTYPE,LABEL,SIZE"]
        stdout: StdioCollector {
            onStreamFinished: {
                var found = [];
                try {
                    var tree = JSON.parse(this.text).blockdevices;
                    for (var i = 0; i < tree.length; i++) {
                        if (tree[i].type !== "disk" || tree[i].name === root.liveDisk) continue;
                        var kids = tree[i].children || [];
                        for (var k = 0; k < kids.length; k++) {
                            var plain = kids[k].fstype === "btrfs" && kids[k].label === "TOREN_ROOT";
                            var sealed = kids[k].fstype === "crypto_LUKS" && kids[k].label === "TOREN_CRYPT";
                            if (plain || sealed) found.push({
                                "part": kids[k].name, "disk": tree[i].name, "encrypted": sealed, "size": Number(kids[k].size),
                                "map": kids.filter(o => Number(o.size) > 0).map(o => ({ "part": o.name, "size": Number(o.size), "fs": o.fstype || "" })),
                                // not the small start-up partitions: Toren's own boot files are renewed there
                                "others": kids.filter(o => o !== kids[k] && Number(o.size) > 3e9 && o.fstype !== "vfat")
                                    .map(o => ({ "part": o.name, "size": Number(o.size), "fs": o.fstype || "" }))
                            });
                        }
                    }
                } catch (e) {}
                root.torens = found.filter(t => root.disks.some(d => d.path === t.disk));
            }
        }
    }
    onIsUefiChanged: if (!isUefi && installMode === "alongside") installMode = "wipe"
    property string filesystem: "btrfs"        // "btrfs" | "ext4"
    property bool encrypt: true
    property string luksPass: ""
    property string luksConfirm: ""

    // Account
    property string username: "toren"
    property string hostname: "toren"
    property string password: ""
    property string passwordConfirm: ""

    // Install execution
    property bool installing: false
    property bool installDone: false
    property bool installOk: false
    property int installProgress: 0
    property string installStatus: I18n.tr("Preparing installation...")
    property string installLog: ""
    property string tempConfigPath: ""
    property int installElapsedSec: 0
    property double installStartMs: 0

    function formatDuration(sec) {
        const s = Math.max(0, Math.floor(sec || 0));
        const mins = Math.floor(s / 60);
        const rem = s % 60;
        const hrs = Math.floor(mins / 60);
        const m = mins % 60;
        const pad = n => (n < 10 ? "0" + n : "" + n);
        return hrs > 0 ? (hrs + ":" + pad(m) + ":" + pad(rem)) : (pad(m) + ":" + pad(rem));
    }

    readonly property int neededGiB: filesystem === "ext4" ? 20 : 11
    readonly property bool diskTooSmall: installMode === "wipe" && selectedInfo !== null && selectedInfo.size < neededGiB * 1073741824
    readonly property bool hasBitLocker: !!(probe && probe.partitions && probe.partitions.some(p => /bitlocker/i.test(p.fs || "")))
    readonly property bool storageValid: {
        if (selectedDisk === "" || diskTooSmall) return false;
        if (reinstalling) return oldReady;
        // 8, as the installer itself asks for when it runs in a terminal
        if (encrypt && (luksPass.length < 8 || luksPass !== luksConfirm)) return false;
        if (installMode === "alongside" && !alongsideReady) return false;
        return true;
    }
    // Alongside: room for Toren is either free space already there, or space
    // freed by shrinking one partition (the probe says which can be shrunk).
    readonly property bool alongsideHasEsp: {
        if (!probe || !probe.partitions) return false;
        for (var i = 0; i < probe.partitions.length; i++) {
            var fs = (probe.partitions[i].fs || "").toLowerCase();
            if (fs === "vfat" || fs === "fat32") return true;
        }
        return false;
    }
    readonly property bool alongsideReady: {
        if (!probe || probe.error) return false;
        if (probe.ptable === "msdos" || !alongsideHasEsp || hasBitLocker) return false;
        if (shrinkPart !== "") return shrinkInfo !== null && shrinkTorenMiB >= 20480;
        return (probe.largestFreeMiB || 0) >= 20480;
    }
    // Names the system uses itself (root, audio, docker...); the installer script
    // refuses them too.
    property var systemNames: ["root"]
    readonly property string usernameProblem: {
        if (!/^[a-z_][a-z0-9_-]{0,31}$/.test(username))
            return I18n.tr("Use small letters, digits, - and _, and start with a letter.");
        if (systemNames.indexOf(username) >= 0)
            return I18n.tr("The system uses this name itself. Choose another.");
        return "";
    }
    readonly property string hostnameProblem: /^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$/.test(hostname.trim())
        ? "" : I18n.tr("Use letters, digits and hyphens.")
    Process {
        running: true
        command: ["sh", "-c", "awk -F: '$3 < 1000 || $3 >= 65000 { print $1 }' /etc/passwd; awk -F: 'NR == FNR { if ($3 >= 1000) person[$1] = 1; next } !($1 in person) { print $1 }' /etc/passwd /etc/group"]
        stdout: StdioCollector { onStreamFinished: root.systemNames = ["root"].concat(this.text.trim().split("\n")) }
    }

    // The chosen keyboard is used while you type here, so a password means the
    // same keys now and at the login screen. The encryption passphrase is the
    // exception: the prompt at start has the English (US) keyboard.
    // In the live session only, never on a system that is already set up.
    readonly property string typingLayout: step === 2 ? "us"
        : (["in", "ru", "ua", "gr"].indexOf(keymap) >= 0 ? "us," + keymap : keymap)
    onTypingLayoutChanged: {
        layoutProc.running = false;
        layoutProc.command = ["sh", "-c", '[ -e /etc/toren-live ] || exit 0; exec hyprctl eval "$1"', "toren-installer-ui",
            'hl.config({ input = { kb_layout = "' + typingLayout + '", kb_options = "' + (typingLayout.indexOf(",") > 0 ? "grp:alt_shift_toggle" : "") + '" } })'];
        layoutProc.running = true;
    }
    Process { id: layoutProc }

    // A time zone that does not exist would quietly become UTC.
    property bool timezoneOk: true
    onTimezoneChanged: { zoneProc.running = false; zoneProc.command = ["sh", "-c", 'test -f "/usr/share/zoneinfo/$1"', "toren-installer-ui", timezone.trim()]; zoneProc.running = true; }
    Process { id: zoneProc; onExited: (code) => root.timezoneOk = code === 0 && /^[A-Za-z]/.test(root.timezone) && root.timezone.indexOf("..") < 0 }

    readonly property bool accountValid: {
        if (reinstalling) return true;   // the old accounts stay
        if (usernameProblem !== "" || hostnameProblem !== "") return false;
        if (password.length < 1 || password !== passwordConfirm) return false;
        return true;
    }
    readonly property bool canAdvance: {
        if (step === 0) return true;
        if (step === 1) return timezoneOk;
        if (step === 2) return storageValid;
        if (step === 3) return true;
        if (step === 4) return accountValid;
        if (step === 5) return storageValid && accountValid && timezoneOk;
        return false;
    }

    function formatBytes(b) {
        if (!b || b <= 0) return "0 GB";
        const gb = b / 1000000000;
        if (gb >= 1000) return (gb / 1000).toFixed(2) + " TB";
        return gb.toFixed(1) + " GB";
    }

    function refreshDisks() {
        disksLoading = true;
        diskError = "";
        diskProc.running = true;
    }

    function parseDisks(raw) {
        try {
            // First line: the disk the live system runs from (may be empty).
            const nl = raw.indexOf("\n");
            liveDisk = nl >= 0 ? raw.slice(0, nl).trim() : "";
            const parsed = JSON.parse(nl >= 0 ? raw.slice(nl + 1) : raw);
            const list = [];
            const devs = (parsed && parsed.blockdevices) ? parsed.blockdevices : [];
            for (let i = 0; i < devs.length; i++) {
                const d = devs[i];
                const name = String(d.name || "");
                const type = String(d.type || "");
                if (!name || type === "rom" || name.indexOf("loop") === 0 || name.indexOf("zram") === 0 || name.indexOf("sr") === 0)
                    continue;
                const path = String(d.path || ("/dev/" + name));
                // Never offer the USB stick Toren is running from: erasing it
                // would pull the system out from under the installer.
                if (liveDisk !== "" && path === liveDisk)
                    continue;
                const size = Number(d.size || 0);
                if (size < 4000000000) continue;
                list.push({
                    "name": name,
                    "path": path,
                    "size": size,
                    "sizeText": formatBytes(size),
                    "model": String(d.model || "Disk").trim(),
                    "tran": String(d.tran || "").toUpperCase(),
                    "removable": d.rm === true || d.rm === "1" || d.rm === 1
                });
            }
            disks = list;
            if (list.length > 0) {
                let found = false;
                for (let i = 0; i < list.length; i++) {
                    if (list[i].path === selectedDisk) { found = true; break; }
                }
                if (!found) {
                    // Prefer the laptop's internal drive over a USB disk.
                    selectedDisk = list[0].path;
                    for (let i = 0; i < list.length; i++) {
                        if (!list[i].removable && list[i].tran !== "USB") { selectedDisk = list[i].path; break; }
                    }
                }
            } else {
                selectedDisk = "";
            }
        } catch (e) {
            disks = [];
            diskError = I18n.tr("Could not enumerate disks.");
        }
        disksLoading = false;
        findProc.running = false;
        findProc.running = true;
    }

    function appendLog(line) {
        const clean = line.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "");
        if (!clean) return;
        installLog += clean + "\n";
        if (!installing) return;
        const lower = clean.toLowerCase();
        if (lower.indexOf("[1/5]") >= 0 || lower.indexOf("partitioning") >= 0) {
            installProgress = Math.max(installProgress, 20);
            installStatus = I18n.tr("Partitioning and formatting drive...");
        } else if (lower.indexOf("[2/5]") >= 0 || lower.indexOf("[3/5]") >= 0 || lower.indexOf("deploying toren") >= 0) {
            installProgress = Math.max(installProgress, 45);
            installStatus = I18n.tr("Installing Toren Linux system files...");
        } else if (lower.indexOf("[4/5]") >= 0 || lower.indexOf("configuring system services") >= 0) {
            installProgress = Math.max(installProgress, 70);
            installStatus = I18n.tr("Configuring user account and locale...");
        } else if (lower.indexOf("[5/5]") >= 0 || lower.indexOf("installing bootloader") >= 0) {
            installProgress = Math.max(installProgress, 88);
            installStatus = I18n.tr("Installing bootloader and initramfs...");
        } else if (lower.indexOf("[kernel]") >= 0) {
            installProgress = Math.max(installProgress, 92);
            installStatus = I18n.tr("Installing the newest Linux kernel...");
        } else if (lower.indexOf("verification") >= 0 || lower.indexOf("installation complete") >= 0) {
            installProgress = Math.max(installProgress, 96);
            installStatus = I18n.tr("Verifying installation...");
        }
    }

    function startInstall() {
        step = root.installStep;
        installing = true;
        installDone = false;
        installOk = false;
        installProgress = 5;
        installStatus = I18n.tr("Starting installer...");
        installLog = "";
        installElapsedSec = 0;
        installStartMs = Date.now();

        const cfg = (reinstalling ? [
            "disk: " + selectedDisk,
            "mode: reinstall",
            "toren_partition: " + torenPart,
            torenHere.encrypted ? ("luks_password_b64: " + Qt.btoa(oldPass)) : "",
            "keep_apps: " + (keepApps ? "yes" : "no"),
            "kernel: " + (newestKernel ? "newest" : "standard"),
            "skip_apps: " + skippedApps.join(" ")
        ] : [
            "disk: " + selectedDisk,
            "mode: " + installMode,
            "filesystem: " + filesystem,
            "encryption: " + (encrypt ? "yes" : "no"),
            encrypt ? ("luks_password_b64: " + Qt.btoa(luksPass)) : "",
            "hostname: " + hostname.trim(),
            "user: " + username.trim(),
            "password_b64: " + Qt.btoa(password),
            "timezone: " + timezone.trim(),
            "locale: " + locale,
            "keyboard: " + keymap,
            "time_format: " + timeFormat,
            "date_format: " + dateFormat,
            "kernel: " + (newestKernel ? "newest" : "standard"),
            (installMode === "alongside" && shrinkPart !== "" && shrinkInfo)
                ? ("shrink_partition: " + shrinkPart) : "",
            (installMode === "alongside" && shrinkPart !== "" && shrinkInfo)
                ? ("shrink_to_mb: " + Math.floor(shrinkInfo.sizeMiB - shrinkTorenMiB)) : ""
        ]).filter(Boolean).join("\n") + "\n";

        // The answers hold the passwords. They travel in the environment (only
        // this user and root can read a process's environment; any account can
        // read its arguments), land in a 0600 file, and that file is removed
        // when the installer ends, whether it succeeded or not.
        const b64 = Qt.btoa(cfg);
        const runner = [
            'set -eu',
            'umask 077',
            'CFG=$(mktemp "${TMPDIR:-/tmp}/toren-installer-XXXXXX.conf")',
            'trap \'rm -f "$CFG"\' EXIT INT TERM',
            'printf %s "$TOREN_INSTALL_ANSWERS" | base64 -d > "$CFG"',
            'unset TOREN_INSTALL_ANSWERS',
            'BIN=/usr/bin/toren-installer',
            '[ -x "$BIN" ] || BIN=/usr/share/toren/installation/toren-installer.sh',
            'rc=0',
            'if [ "$(id -u)" = 0 ]; then',
            '  "$BIN" --config "$CFG" </dev/null || rc=$?',
            'elif sudo -n true 2>/dev/null; then',
            '  sudo "$BIN" --config "$CFG" </dev/null || rc=$?',
            'else',
            '  pkexec "$BIN" --config "$CFG" </dev/null || rc=$?',
            'fi',
            'exit "$rc"'
        ].join("\n");

        installProc.environment = { "TOREN_INSTALL_ANSWERS": b64 };
        installProc.command = ["sh", "-c", runner, "toren-installer-ui"];
        installProc.running = true;
    }

    Component.onCompleted: { refreshDisks(); refreshNetwork(); }

    Process {
        id: netStateProc
        command: ["sh", "-c", "nmcli -t -f STATE general 2>/dev/null || (ip route show default | grep -q . && echo connected)"]
        stdout: StdioCollector {
            onStreamFinished: {
                var wasOnline = root.online;
                var st = this.text.trim();
                // "connected (local only)" and "(site only)" reach no internet
                root.online = st === "connected";
                if (root.online && !wasOnline) root.detectTimezone();
                if (!root.online && root.wifiList.length === 0) root.scanWifi();
                root.askKernels();
            }
        }
    }
    // Rechecked while the first page is open, so a cable plugged in, or a
    // network joined from the panel, is noticed.
    Timer {
        interval: 5000
        repeat: true
        running: (root.step <= 1 || root.step === 3) && !root.installing
        onTriggered: root.refreshNetwork()
    }
    Process {
        id: wifiScanProc
        command: ["nmcli", "-t", "-f", "SSID,SIGNAL,SECURITY", "device", "wifi", "list", "--rescan", "yes"]
        stdout: StdioCollector {
            onStreamFinished: {
                var seen = {}, out = [];
                var lines = this.text.split("\n");
                for (var i = 0; i < lines.length; i++) {
                    // nmcli -t escapes ':' inside a field as '\:'
                    var parts = lines[i].replace(/\\:/g, "\u0001").split(":");
                    if (parts.length < 3) continue;
                    var ssid = parts[0].replace(/\u0001/g, ":");
                    if (ssid === "" || seen[ssid]) continue;
                    seen[ssid] = true;
                    out.push({ "ssid": ssid, "signal": parseInt(parts[1]) || 0, "secure": parts[2] !== "" && parts[2] !== "--" });
                }
                out.sort(function (a, b) { return b.signal - a.signal; });
                root.wifiList = out.slice(0, 8);
            }
        }
    }
    Process {
        id: wifiConnectProc
        stdout: StdioCollector {}
        stderr: StdioCollector { id: wifiErr }
        onExited: (code) => {
            if (code === 0) { root.wifiStatus = ""; root.wifiPass = ""; root.refreshNetwork(); }
            else root.wifiStatus = I18n.tr("Could not connect: %1").arg(wifiErr.text.trim() || I18n.tr("check the password"));
        }
    }
    Process {
        id: tzDetectProc
        command: ["curl", "-fsS", "--max-time", "6", "https://ipwho.is/?fields=timezone"]
        stdout: StdioCollector {
            onStreamFinished: {
                var z = "";
                try { var d = JSON.parse(this.text); z = (d && d.timezone && d.timezone.id) ? d.timezone.id : ""; } catch (e) { z = ""; }
                if (!/^[A-Za-z_]+(\/[A-Za-z0-9_+-]+)+$/.test(z) && z !== "UTC") return;
                root.detectedTimezone = z;
                if (!root.timezoneTouched) root.timezone = z;
            }
        }
    }

    Process {
        id: diskProc
        // Prints the live boot disk on the first line, then the drives as JSON.
        command: ["sh", "-c", [
            'src=$(findmnt -no SOURCE /run/initramfs/live 2>/dev/null | head -n1 || true)',
            '[ -n "$src" ] || src=$(blkid -L TOREN_LIVE 2>/dev/null | head -n1 || true)',
            'live=""',
            'if [ -n "$src" ] && [ -b "$src" ]; then',
            '  live=$(lsblk -rsno NAME,TYPE "$src" 2>/dev/null | awk \'$2 == "disk" { print "/dev/" $1; exit }\')',
            'fi',
            'printf "%s\\n" "$live"',
            'exec lsblk -J -d -b -o NAME,PATH,SIZE,MODEL,TRAN,RM,TYPE'
        ].join("\n")]
        stdout: StdioCollector {
            onStreamFinished: root.parseDisks(this.text)
        }
        onExited: (code) => {
            if (code !== 0 && root.disksLoading) {
                root.disksLoading = false;
                root.diskError = I18n.tr("lsblk failed to list drives.");
            }
        }
    }

    Process {
        id: probeProc
        property string disk: ""
        stdout: StdioCollector { id: probeOut }
        onExited: (code) => {
            // Stopped because another disk was chosen: that one's answer is coming
            if (running || disk !== root.selectedDisk || root.installMode !== "alongside") return;
            root.probing = false;
            try { root.probe = JSON.parse(probeOut.text); }
            catch (e) { root.probe = { "error": I18n.tr("Could not read the disk (%1)").arg(code) }; }
        }
    }

    Process {
        id: bootModeProc
        command: ["sh", "-c", "[ -d /sys/firmware/efi ] && echo uefi || echo bios"]
        running: true
        stdout: StdioCollector { onStreamFinished: root.isUefi = (this.text.trim() !== "bios") }
    }

    Process {
        id: installProc
        stdout: SplitParser { onRead: line => root.appendLog(line) }
        stderr: SplitParser { onRead: line => root.appendLog(line) }
        onExited: (code) => {
            if (root.installStartMs > 0)
                root.installElapsedSec = Math.max(0, Math.floor((Date.now() - root.installStartMs) / 1000));
            root.installing = false;
            root.installDone = true;
            root.installOk = (code === 0);
            if (code === 0) {
                root.installProgress = 100;
                root.installStatus = I18n.tr("Installation complete!");
                restartHelper.running = true;
            } else {
                root.installStatus = I18n.tr("Installation failed (exit code %1).").arg(code);
            }
        }
    }

    Timer {
        id: installElapsedTimer
        interval: 1000
        repeat: true
        running: root.installing
        onTriggered: {
            if (root.installStartMs > 0)
                root.installElapsedSec = Math.max(0, Math.floor((Date.now() - root.installStartMs) / 1000));
        }
    }

    Process {
        // Waits, as root and in memory, for the stick to be taken out: the button
        // below cannot start anything after that. See the script.
        id: restartHelper
        command: ["sudo", "-n", "/usr/share/toren/session/toren-live-restart", root.restartRequest]
    }
    readonly property string restartRequest: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/toren-restart"
    property bool restarting: false
    FileView { id: restartFile; path: root.restartRequest; preload: false; printErrors: false }
    Process {
        id: rebootProc
        command: ["sh", "-c", "loginctl reboot || sudo -n reboot || sudo -n /sbin/reboot"]
    }
    // ── look ────────────────────────────────────────────────────────────────
    // Nothing here moves by itself: in a virtual machine the processor draws the
    // window, and it is busy installing.
    HoverHandler {
        id: look
        enabled: root.hello
        onPointChanged: {
            root.lookX = Math.max(-1, Math.min(1, point.position.x / root.width * 2 - 1));
            root.lookY = Math.max(-1, Math.min(1, point.position.y / root.height * 2 - 1));
        }
    }
    property real lookX: 0
    property real lookY: 0
    Behavior on lookX { SmoothedAnimation { duration: 500; velocity: -1 } }
    Behavior on lookY { SmoothedAnimation { duration: 500; velocity: -1 } }

    Image {
        id: wall
        anchors.fill: parent
        source: "file://" + Quickshell.env("HOME") + "/.config/toren/current/background"
        sourceSize.height: 900
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    // Blurred once and kept, not once per frame
    Item {
        anchors.fill: parent
        opacity: root.hello ? 0 : 1
        visible: opacity > 0
        layer.enabled: true
        Behavior on opacity { NumberAnimation { duration: 420 } }
        MultiEffect {
            anchors.fill: parent
            source: wall
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1
            blurMax: 64
        }
    }
    Rectangle {
        anchors.fill: parent
        color: Tokens.paper
        opacity: root.hello ? 0.38 : 0.72
        Behavior on opacity { NumberAnimation { duration: 420 } }
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(Tokens.paper, 0.75) }
            GradientStop { position: 0.65; color: Qt.alpha(Tokens.paper, 0) }
        }
    }

    // ── opening page ────────────────────────────────────────────────────────
    Item {
        id: helloPage
        anchors.fill: parent
        opacity: root.hello ? 1 : 0
        visible: opacity > 0
        enabled: root.hello
        Behavior on opacity { NumberAnimation { duration: 300 } }

        Mask {
            width: parent.width * 0.58
            height: width
            x: parent.width * 0.76 - width / 2 + root.lookX * 18
            y: parent.height / 2 - height * 0.500 + root.lookY * 12
        }
        Column {
            x: 40
            width: parent.width * 0.52
            anchors.verticalCenter: parent.verticalCenter
            spacing: 18
            Eyebrow { number: "00" }
            Title { width: parent.width; text: I18n.tr("Install Toren"); font.pixelSize: 84; font.letterSpacing: -4 }
            Text {
                width: Math.min(parent.width, 440)
                text: I18n.tr("A few questions, then it installs by itself. Nothing is written to your drive until you say so.")
                color: Tokens.ink
                font.family: Tokens.ui
                font.pixelSize: 18
                lineHeight: 1.25
                wrapMode: Text.WordWrap
            }
            Row {
                topPadding: 12
                spacing: Tokens.s3
                ActionBtn { primary: true; big: true; text: I18n.tr("Start"); onClicked: { if (root.reinstalling) { root.installMode = "wipe"; root.step = 0; } root.hello = false; } }
                ActionBtn { big: true; text: I18n.tr("Try Toren Linux"); onClicked: Qt.quit() }
            }
            // Toren is on this computer already
            Press {
                visible: root.torens.length > 0
                width: Math.min(parent.width, 460)
                height: againText.implicitHeight + 32
                radius: 2
                color: hovered ? root.glassLit : Qt.alpha(Tokens.paper, 0.45)
                border.width: 1
                border.color: Tokens.sun
                text: I18n.tr("Reinstall Toren, keep my files")
                onClicked: root.startReinstall()
                Column {
                    id: againText
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 18 }
                    spacing: 4
                    Text { width: parent.width; text: I18n.tr("Reinstall Toren, keep my files"); color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: 17; font.weight: Font.DemiBold }
                    Text { width: parent.width; text: I18n.tr("Toren is already on this computer. Get a fresh system with the same files, accounts and apps."); color: Tokens.inkDim; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall; wrapMode: Text.WordWrap }
                }
            }
        }
    }

    // ── the questions ───────────────────────────────────────────────────────
    Item {
        anchors.fill: parent
        opacity: root.hello ? 0 : 1
        visible: opacity > 0
        enabled: !root.hello
        Behavior on opacity { NumberAnimation { duration: 300 } }

        // Progress along the top
        Row {
            id: bars
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 28 }
            spacing: 8
            Repeater {
                model: root.steps.length
                Rectangle {
                    required property int index
                    width: (bars.width - bars.spacing * (root.steps.length - 1)) / root.steps.length
                    height: 5
                    radius: 3
                    color: index <= root.step ? Tokens.sun : root.glassLit
                    Behavior on color { ColorAnimation { duration: 240 } }
                }
            }
        }

        Item {
            id: questions
            visible: root.step < root.installStep
            anchors { left: parent.left; right: parent.right; top: bars.bottom; bottom: footerBar.top; leftMargin: 32; rightMargin: 24; topMargin: 24 }

            // What this step is
            Column {
                id: words
                width: parent.width * 0.31
                anchors.verticalCenter: parent.verticalCenter
                spacing: 14
                Eyebrow { number: "0" + (root.step + 1) }
                Title { width: parent.width; text: root.steps[root.step].title; font.pixelSize: root.width >= 1000 ? 48 : 36 }
                Text {
                    width: parent.width
                    text: root.steps[root.step].desc
                    color: Tokens.inkDim
                    font.family: Tokens.ui
                    font.pixelSize: 16
                    lineHeight: 1.25
                    wrapMode: Text.WordWrap
                }
            }

            Flickable {
                id: bodyFlick
                anchors { left: words.right; right: parent.right; top: parent.top; bottom: parent.bottom; leftMargin: 32 }
                contentWidth: width
                contentHeight: Math.max(height, stepContent.implicitHeight + 8)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {
                    id: bar
                    policy: bodyFlick.contentHeight > bodyFlick.height + 1 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    contentItem: Rectangle { implicitWidth: 5; radius: 3; color: Qt.alpha(Tokens.ink, bar.pressed ? 0.6 : 0.3) }
                }
                Connections {
                    target: root
                    function onStepChanged() { bodyFlick.contentY = 0; arrive.restart(); }
                }

                Column {
                    id: stepContent
                    width: bodyFlick.width - 16
                    // Short pages sit in the middle, like the words beside them
                    y: Math.max(0, (bodyFlick.height - implicitHeight) / 2)
                    spacing: Tokens.s5
                    transform: Translate { id: slide }
                    ParallelAnimation {
                        id: arrive
                        NumberAnimation { target: stepContent; property: "opacity"; from: 0; to: 1; duration: 320 }
                        NumberAnimation { target: slide; property: "y"; from: 28; to: 0; duration: 420; easing.type: Easing.OutCubic }
                    }

                    // ── STEP 0: REGION ─────────────────────────────────────
                    Column {
                        width: parent.width
                        spacing: Tokens.s4
                        visible: root.step === 0

                        Card {
                            width: parent.width
                            label: I18n.tr("NETWORK")
                            Text {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: root.online
                                    ? I18n.tr("Connected to the internet.")
                                    : I18n.tr("Not connected. Toren installs without a connection, but connect now to get the time zone and the fastest package mirror set up for you.")
                                color: root.online ? Tokens.ink : Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Flow {
                                width: parent.width
                                spacing: Tokens.s2
                                visible: !root.online && root.wifiList.length > 0
                                Repeater {
                                    model: root.wifiList
                                    delegate: ChoiceChip {
                                        required property var modelData
                                        text: modelData.ssid + "  " + modelData.signal + "%" + (modelData.secure ? "  " + I18n.tr("secured") : "")
                                        selected: root.wifiSsid === modelData.ssid
                                        onClicked: { root.wifiSsid = modelData.ssid; root.wifiPass = ""; }
                                    }
                                }
                            }
                            Row {
                                spacing: Tokens.s2
                                visible: !root.online
                                SecretBox {
                                    width: 260
                                    visible: root.wifiSsid !== ""
                                    placeholderText: I18n.tr("Wi-Fi password")
                                    text: root.wifiPass
                                    onTextEdited: root.wifiPass = text
                                    onAccepted: root.connectWifi()
                                }
                                ActionBtn {
                                    visible: root.wifiSsid !== ""
                                    primary: true
                                    text: I18n.tr("Connect")
                                    onClicked: root.connectWifi()
                                }
                                ActionBtn {
                                    text: I18n.tr("Scan for Wi-Fi")
                                    onClicked: root.scanWifi()
                                }
                            }
                            Text {
                                visible: root.wifiStatus !== "" && !root.online
                                text: root.wifiStatus
                                color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                        }

                        Card {
                            width: parent.width
                            label: I18n.tr("LANGUAGE & LOCALE")
                            Flow {
                                width: parent.width
                                spacing: Tokens.s2
                                Repeater {
                                    model: root.locales
                                    delegate: ChoiceChip {
                                        required property var modelData
                                        text: modelData.label
                                        selected: root.locale === modelData.code
                                        onClicked: root.locale = modelData.code
                                    }
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            label: I18n.tr("KEYBOARD LAYOUT")
                            Flow {
                                width: parent.width
                                spacing: Tokens.s2
                                Repeater {
                                    model: root.keymaps
                                    delegate: ChoiceChip {
                                        required property var modelData
                                        text: modelData.label
                                        selected: root.keymap === modelData.code
                                        onClicked: root.keymap = modelData.code
                                    }
                                }
                            }
                        }
                    }

                    // ── STEP 1: TIMEZONE & FORMAT ──────────────────────────
                    Column {
                        width: parent.width
                        spacing: Tokens.s4
                        visible: root.step === 1

                        Card {
                            width: parent.width
                            label: I18n.tr("WORLD MAP")
                            Rectangle {
                                width: parent.width
                                height: Math.min(360, Math.max(270, Math.round((parent.width - Tokens.s4 * 2) / 2) + 86))
                                radius: 2
                                color: root.glass
                                border.width: Tokens.border
                                border.color: root.edge

                                HubUi.TimezoneMapView {
                                    id: tzMapInline
                                    anchors.fill: parent
                                    anchors.margins: Tokens.s4
                                    active: root.step === 1
                                    currentZone: root.timezone
                                    autoApply: true
                                    showSearch: true
                                    showFooter: true
                                    onApplied: (z) => root.setTimezone(z)
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            label: I18n.tr("TIMEZONE")
                            Row {
                                spacing: Tokens.s3
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.timezone
                                    color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fBody
                                }
                                ActionBtn {
                                    visible: root.online
                                    text: I18n.tr("Detect again")
                                    onClicked: { root.timezoneTouched = false; root.detectTimezone(); }
                                }
                            }
                            Text {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: (root.detectedTimezone !== "" && root.timezone === root.detectedTimezone)
                                    ? I18n.tr("Detected from your internet connection. Click the map or edit below to change it.")
                                    : (root.online ? "" : I18n.tr("Click a location on the map, search a city above, or enter an IANA timezone below."))
                                visible: text !== ""
                                color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            FieldBox {
                                width: parent.width
                                placeholderText: I18n.tr("Or enter IANA timezone (e.g. Europe/Paris)")
                                text: root.timezone
                                onTextEdited: root.setTimezone(text)
                            }
                            Text {
                                visible: !root.timezoneOk
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: I18n.tr("There is no such time zone. Pick a place on the map.")
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                        }

                        Card {
                            width: parent.width
                            label: I18n.tr("TIME FORMAT")
                            Flow {
                                width: parent.width
                                spacing: Tokens.s2
                                Repeater {
                                    model: root.timeFormats
                                    delegate: ChoiceChip {
                                        required property var modelData
                                        text: modelData.label
                                        selected: root.timeFormat === modelData.code
                                        onClicked: root.timeFormat = modelData.code
                                    }
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            label: I18n.tr("DATE FORMAT")
                            Flow {
                                width: parent.width
                                spacing: Tokens.s2
                                Repeater {
                                    model: root.dateFormats
                                    delegate: ChoiceChip {
                                        required property var modelData
                                        text: modelData.label
                                        selected: root.dateFormat === modelData.code
                                        onClicked: root.dateFormat = modelData.code
                                    }
                                }
                            }
                            Text {
                                text: I18n.tr("Sample format: %1").arg(root.formatPreview())
                                color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fSmall
                            }
                        }
                    }

                    // ── STEP 2: DISK & STORAGE ─────────────────────────────
                    Column {
                        width: parent.width
                        spacing: Tokens.s4
                        visible: root.step === 2

                        Row {
                            width: parent.width
                            Text {
                                width: parent.width - refreshBtn.width
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.reinstalling ? I18n.tr("WHERE TOREN IS NOW") : I18n.tr("TARGET DRIVE")
                                color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fMicro; font.letterSpacing: Tokens.trackLabel
                            }
                            ActionBtn {
                                id: refreshBtn
                                text: I18n.tr("Refresh")
                                onClicked: root.refreshDisks()
                            }
                        }

                        Text {
                            visible: root.disksLoading
                            text: I18n.tr("Scanning drives...")
                            color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                        }

                        Text {
                            visible: !root.disksLoading && (root.disks.length === 0 || root.diskError !== "")
                            text: root.diskError !== "" ? root.diskError : I18n.tr("No physical drives (>= 4 GB) detected.")
                            color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                        }

                        // A reinstall is about one partition, so that is what is
                        // shown: the whole drive here reads as if it were erased.
                        Column {
                            visible: root.reinstalling
                            width: parent.width
                            spacing: Tokens.s2
                            Repeater {
                                model: root.torens
                                delegate: Press {
                                    id: torenTile
                                    required property var modelData
                                    readonly property bool sel: root.torenPart === modelData.part
                                    width: parent.width
                                    implicitHeight: torenBody.implicitHeight + 36
                                    radius: 2
                                    color: sel ? root.glass : (hovered ? root.glassLit : root.glass)
                                    border.width: 1
                                    border.color: sel ? Qt.alpha(Tokens.sun, 0.45) : root.edge
                                    text: I18n.tr("Toren Linux")
                                    onClicked: root.pickToren(modelData)
                                    Corners { visible: torenTile.sel }
                                    Column {
                                        id: torenBody
                                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
                                        spacing: 16
                                        Row {
                                            width: parent.width
                                            Column {
                                                width: parent.width - torenSize.width
                                                spacing: 3
                                                Text { width: parent.width; elide: Text.ElideRight; text: torenTile.text; color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: 18; font.weight: Font.DemiBold }
                                                Text { width: parent.width; elide: Text.ElideRight; text: root.diskName(torenTile.modelData.disk) + (torenTile.modelData.encrypted ? "  /  " + I18n.tr("encrypted") : ""); color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fMicro }
                                            }
                                            Text { id: torenSize; anchors.verticalCenter: parent.verticalCenter; text: root.gb(torenTile.modelData.size); color: Tokens.sun; font.family: Tokens.mono; font.pixelSize: 24 }
                                        }
                                        DriveMap { width: parent.width; parts: torenTile.modelData.map; mine: torenTile.modelData.part }
                                    }
                                }
                            }
                        }

                        Column {
                            visible: !root.reinstalling
                            width: parent.width
                            spacing: Tokens.s2
                            Repeater {
                                model: root.disks
                                delegate: Press {
                                    required property var modelData
                                    readonly property bool sel: root.selectedDisk === modelData.path
                                    width: parent.width
                                    height: 66
                                    radius: 2
                                    text: (modelData.model || modelData.path) + ", " + modelData.sizeText
                                    onClicked: root.selectedDisk = modelData.path
                                    color: sel ? Qt.alpha(Tokens.sun, 0.06) : (hovered ? root.glassLit : root.glass)
                                    border.width: 1
                                    border.color: sel ? Qt.alpha(Tokens.sun, 0.45) : root.edge
                                    Corners { visible: parent.sel }

                                    Row {
                                        anchors.fill: parent
                                        anchors.leftMargin: Tokens.s4
                                        anchors.rightMargin: Tokens.s4
                                        spacing: Tokens.s3

                                        Column {
                                            width: parent.width - sizeLbl.width - Tokens.s3
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 2
                                            Text {
                                                text: modelData.model || modelData.path
                                                color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: 16; font.weight: Font.DemiBold
                                            }
                                            Text {
                                                text: modelData.path + "  \u00b7  " + (modelData.tran ? modelData.tran : I18n.tr("Local disk"))
                                                color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fMicro
                                            }
                                        }

                                        Text {
                                            id: sizeLbl
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.sizeText
                                            color: sel ? Tokens.sun : Tokens.ink; font.family: Tokens.mono; font.pixelSize: 19
                                        }
                                    }
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            label: I18n.tr("INSTALLATION TYPE")
                            ChoiceTile {
                                visible: root.torens.length > 0
                                width: parent.width
                                text: I18n.tr("Reinstall Toren, keep my files")
                                line: I18n.tr("A fresh system. Files, accounts, settings and apps stay. Other systems are not touched.")
                                selected: root.reinstalling
                                onClicked: root.pickToren(root.torenHere || root.torens[0])
                            }
                            Row {
                                width: parent.width
                                spacing: Tokens.s3
                                ChoiceTile {
                                    id: wipeTile
                                    height: Math.max(implicitHeight, besideTile.implicitHeight)
                                    width: (parent.width - Tokens.s3) / 2
                                    text: I18n.tr("Erase disk and install Toren")
                                    line: I18n.tr("Everything on the drive is removed.")
                                    selected: root.installMode === "wipe"
                                    onClicked: root.installMode = "wipe"
                                }
                                ChoiceTile {
                                    id: besideTile
                                    height: Math.max(implicitHeight, wipeTile.implicitHeight)
                                    width: (parent.width - Tokens.s3) / 2
                                    text: I18n.tr("Install alongside existing OS")
                                    line: I18n.tr("Keep what is there and choose at every start.")
                                    selected: root.installMode === "alongside"
                                    enabled: root.isUefi
                                    onClicked: root.installMode = "alongside"
                                }
                            }
                            Text {
                                visible: root.diskTooSmall
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: I18n.tr("This drive is too small: Toren needs at least %1 GB.").arg(root.neededGiB)
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Text {
                                visible: root.installMode === "alongside" && root.hasBitLocker
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: I18n.tr("Windows encrypts this drive with BitLocker. Turn BitLocker off in Windows first, then come back.")
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Text {
                                visible: root.installMode === "alongside" && root.probe !== null && !root.probe.error && root.probe.ptable === "msdos"
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: I18n.tr("This drive has an old partition table (MBR), which cannot be shared. Choose to erase it instead.")
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Text {
                                visible: root.installMode === "alongside" && root.probe !== null && !root.probe.error && root.probe.ptable !== "msdos" && !root.alongsideHasEsp
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: I18n.tr("No EFI partition was found on this drive, so there is nothing to install alongside.")
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Text {
                                visible: !root.isUefi
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: I18n.tr("Installing alongside another system needs UEFI, and this live session started in Legacy BIOS mode. Restart, pick the USB entry marked UEFI in the boot menu (with CSM/Legacy off), or in a virtual machine turn on UEFI firmware.")
                                color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                        }

                        // ── Reinstall: what was found, and what stays ──
                        Card {
                            width: parent.width
                            visible: root.reinstalling
                            label: I18n.tr("YOUR TOREN")
                            Text {
                                visible: !!root.torenHere && root.torenHere.encrypted && !root.oldReady
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: I18n.tr("This drive is encrypted. Type the passphrase you type when the computer starts.")
                                color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Row {
                                visible: !!root.torenHere && root.torenHere.encrypted && !root.oldReady
                                width: parent.width
                                spacing: Tokens.s2
                                SecretBox {
                                    width: parent.width - unlockBtn.width - Tokens.s2
                                    placeholderText: I18n.tr("Encryption passphrase")
                                    text: root.oldPass
                                    onTextEdited: root.oldPass = text
                                    onAccepted: root.inspectToren()
                                }
                                ActionBtn { id: unlockBtn; primary: true; enabled: root.oldPass !== "" && !root.inspecting; text: I18n.tr("Unlock"); onClicked: root.inspectToren() }
                            }
                            Text {
                                visible: text !== ""
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: root.inspecting ? I18n.tr("Looking at the old system...")
                                    : !root.oldToren ? ""
                                    : root.oldToren.error === "wrong passphrase" ? I18n.tr("That is not the passphrase of this drive.")
                                    : root.oldToren.error ? I18n.tr("This one cannot be reinstalled: %1.").arg(root.oldToren.error)
                                    : root.oldToren.users.length === 0 ? I18n.tr("No account with a home folder was found in it.")
                                    : root.oldToren.freeMiB < root.oldToren.needMiB ? I18n.tr("It needs %1 free beside the old system, and there is %2. Delete something large first.").arg(root.gib(root.oldToren.needMiB)).arg(root.gib(root.oldToren.freeMiB))
                                    : ""
                                color: root.inspecting ? Tokens.inkMuted : Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Text {
                                visible: root.oldReady
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: root.oldReady ? I18n.tr("Stays: everything in the home folder of %1, with the same passwords, Wi-Fi networks, language and time zone.").arg(root.oldToren.users.join(", ")) : ""
                                color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: 15
                            }
                            Text {
                                visible: root.oldReady
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: I18n.tr("Replaced: the system itself. What programs keep in system folders, such as databases and Docker containers, is not carried over.")
                                color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                        }
                        Card {
                            width: parent.width
                            visible: root.reinstalling && root.oldReady && root.oldToren.apps.length + root.oldToren.flatpaks.length > 0
                            label: I18n.tr("YOUR APPS")
                            Flow {
                                width: parent.width
                                spacing: Tokens.s2
                                ChoiceChip {
                                    text: root.keepApps ? I18n.tr("Install my apps again: On") : I18n.tr("Install my apps again: Off")
                                    selected: root.keepApps
                                    onClicked: root.keepApps = !root.keepApps
                                }
                            }
                            Text {
                                visible: root.keepApps
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: I18n.tr("They are downloaded after the first start. Click one to leave it out.")
                                    + (root.oldReady && root.oldToren.flatpaks.length > 0 ? " " + I18n.tr("Flatpak apps (%1) come along as they are.").arg(root.oldToren.flatpaks.length) : "")
                                color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Flow {
                                visible: root.keepApps
                                width: parent.width
                                spacing: Tokens.s2
                                Repeater {
                                    model: root.oldReady ? root.oldToren.apps : []
                                    delegate: ChoiceChip {
                                        required property string modelData
                                        text: modelData
                                        selected: root.skippedApps.indexOf(modelData) < 0
                                        onClicked: root.toggleApp(modelData)
                                    }
                                }
                            }
                        }

                        // ── Alongside: what is on the disk, and where Toren goes ──
                        Card {
                            width: parent.width
                            visible: root.installMode === "alongside" && root.selectedDisk !== ""
                            label: I18n.tr("FOUND ON THIS DISK")
                            Text {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                                text: root.probing ? I18n.tr("Looking at the disk...")
                                    : (root.probe && root.probe.error) ? root.probe.error
                                    : (root.probe && root.probe.systems && root.probe.systems.length > 0)
                                        ? I18n.tr("These stay as they are and are added to Toren's boot menu:")
                                        : I18n.tr("No other system was found on this disk.")
                            }
                            Repeater {
                                model: (root.probe && root.probe.systems) ? root.probe.systems : []
                                delegate: Text {
                                    required property var modelData
                                    text: "\u2022  " + modelData.name + "   (" + modelData.device + ")"
                                    color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fBody
                                }
                            }
                            Text {
                                visible: root.probe !== null && !root.probe.error && root.probe.partitions && root.probe.partitions.length > 0
                                text: I18n.tr("PARTITIONS ON THIS DISK")
                                color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fMicro; font.letterSpacing: Tokens.trackLabel
                            }
                            Repeater {
                                model: (root.probe && root.probe.partitions) ? root.probe.partitions : []
                                delegate: Text {
                                    required property var modelData
                                    width: parent ? parent.width : 0
                                    wrapMode: Text.WordWrap
                                    text: "\u2022  " + modelData.device
                                        + (modelData.label ? " — " + modelData.label : "")
                                        + " (" + (modelData.fs ? modelData.fs.toUpperCase() : I18n.tr("unformatted")) + ", " + root.gib(modelData.sizeMiB) + ")"
                                    color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                                }
                            }

                            Text { visible: root.probe !== null && !root.probe.error; text: I18n.tr("ROOM FOR TOREN"); color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fMicro; font.letterSpacing: Tokens.trackLabel }
                            Flow {
                                width: parent.width
                                spacing: Tokens.s2
                                visible: root.probe !== null && !root.probe.error
                                ChoiceChip {
                                    visible: root.probe !== null && (root.probe.largestFreeMiB || 0) >= 20480
                                    text: I18n.tr("Use free space (%1)").arg(root.probe ? root.gib(root.probe.largestFreeMiB || 0) : "")
                                    selected: root.shrinkPart === ""
                                    onClicked: root.shrinkPart = ""
                                }
                                Repeater {
                                    model: root.shrinkable
                                    delegate: ChoiceChip {
                                        required property var modelData
                                        text: I18n.tr("Shrink %1").arg((modelData.label || modelData.device) + " (" + modelData.fs.toUpperCase() + ", " + root.gib(modelData.sizeMiB) + ")")
                                        selected: root.shrinkPart === modelData.device
                                        onClicked: {
                                            root.shrinkPart = modelData.device;
                                            // start in the middle of what is possible
                                            var most = modelData.sizeMiB - modelData.keepMiB;
                                            root.shrinkTorenMiB = Math.max(20480, Math.min(most, Math.round((20480 + most) / 2)));
                                        }
                                    }
                                }
                            }
                            Text {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                visible: root.probe !== null && !root.probe.error && (root.probe.largestFreeMiB || 0) < 20480 && root.shrinkable.length === 0
                                text: I18n.tr("There is not 20 GB of free space, and no partition can be shrunk to make it. Free some space in the other system first, or erase the disk instead.")
                                color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Repeater {
                                model: (root.probe && root.probe.partitions) ? root.probe.partitions.filter(function (p) { return !p.shrinkable && p.sizeMiB >= 2048; }) : []
                                delegate: Text {
                                    required property var modelData
                                    width: parent ? parent.width : 0
                                    wrapMode: Text.WordWrap
                                    text: I18n.tr("%1 cannot be shrunk: %2").arg(modelData.label || modelData.device).arg(modelData.reason)
                                    color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                                }
                            }

                            Column {
                                width: parent.width
                                spacing: Tokens.s1
                                visible: root.shrinkInfo !== null
                                Slider {
                                    id: shrinkSlider
                                    width: parent.width
                                    implicitHeight: 24
                                    from: 20480
                                    to: root.shrinkInfo ? Math.max(20480, root.shrinkInfo.sizeMiB - root.shrinkInfo.keepMiB) : 20480
                                    stepSize: 1024
                                    value: root.shrinkTorenMiB
                                    onMoved: root.shrinkTorenMiB = value

                                    background: Rectangle {
                                        x: shrinkSlider.leftPadding
                                        y: shrinkSlider.topPadding + shrinkSlider.availableHeight / 2 - height / 2
                                        implicitWidth: 200
                                        implicitHeight: 6
                                        width: shrinkSlider.availableWidth
                                        height: implicitHeight
                                        radius: 3
                                        color: Tokens.tint10
                                        border.width: 1
                                        border.color: root.edge

                                        Rectangle {
                                            width: shrinkSlider.visualPosition * parent.width
                                            height: parent.height
                                            radius: 3
                                            color: Tokens.ink
                                        }
                                    }

                                    handle: Rectangle {
                                        x: shrinkSlider.leftPadding + shrinkSlider.visualPosition * (shrinkSlider.availableWidth - width)
                                        y: shrinkSlider.topPadding + shrinkSlider.availableHeight / 2 - height / 2
                                        implicitWidth: 16
                                        implicitHeight: 16
                                        radius: 2
                                        color: Tokens.ink
                                        border.width: 2
                                        border.color: Tokens.paper
                                    }
                                }
                                Item {
                                    width: parent.width
                                    height: minLbl.implicitHeight
                                    Text {
                                        id: minLbl
                                        anchors.left: parent.left
                                        text: root.gib(shrinkSlider.from)
                                        color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fMicro
                                    }
                                    Text {
                                        anchors.right: parent.right
                                        text: root.gib(shrinkSlider.to)
                                        color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fMicro
                                    }
                                }
                                Text {
                                    width: parent.width
                                    wrapMode: Text.WordWrap
                                    text: root.shrinkInfo
                                        ? I18n.tr("Toren gets %1. %2 keeps %3.").arg(root.gib(root.shrinkTorenMiB)).arg(root.shrinkInfo.label || root.shrinkInfo.device).arg(root.gib(root.shrinkInfo.sizeMiB - root.shrinkTorenMiB))
                                        : ""
                                    color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fBody
                                }
                                Text {
                                    width: parent.width
                                    wrapMode: Text.WordWrap
                                    text: (root.probe && root.probe.systems && root.probe.systems.some(s => /windows/i.test(String(s.name || ""))))
                                        ? I18n.tr("Back up anything important first. Windows checks its disk once the next time it starts; that is expected.")
                                        : I18n.tr("Back up anything important first.")
                                    color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            label: I18n.tr("FILESYSTEM & ENCRYPTION")
                            visible: !root.reinstalling
                            Flow {
                                width: parent.width
                                spacing: Tokens.s2
                                ChoiceChip { text: "Btrfs (Recommended)"; selected: root.filesystem === "btrfs"; onClicked: root.filesystem = "btrfs" }
                                ChoiceChip { text: "ext4"; selected: root.filesystem === "ext4"; onClicked: root.filesystem = "ext4" }
                                ChoiceChip {
                                    text: root.encrypt ? I18n.tr("LUKS2 Encryption: On") : I18n.tr("LUKS2 Encryption: Off")
                                    selected: root.encrypt
                                    onClicked: root.encrypt = !root.encrypt
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            label: I18n.tr("ENCRYPTION PASSPHRASE")
                            visible: root.encrypt && !root.reinstalling
                            Text {
                                visible: root.keymap !== "us"
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: I18n.tr("This one is typed with the English (US) keyboard, here and every time the computer starts.")
                                color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            SecretBox {
                                width: parent.width
                                placeholderText: I18n.tr("Encryption passphrase (min 8 characters)")
                                text: root.luksPass
                                onTextEdited: root.luksPass = text
                            }
                            SecretBox {
                                width: parent.width
                                placeholderText: I18n.tr("Confirm encryption passphrase")
                                text: root.luksConfirm
                                onTextEdited: root.luksConfirm = text
                            }
                            Text {
                                visible: root.capsLock
                                text: I18n.tr("Caps Lock is on.")
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Text {
                                visible: root.luksPass.length > 0 && root.luksPass.length < 8
                                text: I18n.tr("Passphrase must be at least 8 characters.")
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fMicro
                            }
                            Text {
                                visible: root.luksPass.length >= 8 && root.luksPass !== root.luksConfirm
                                text: I18n.tr("Passphrases do not match.")
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fMicro
                            }
                        }
                    }

                    // ── STEP 3: LINUX KERNEL ───────────────────────────────
                    Column {
                        width: parent.width
                        spacing: Tokens.s3
                        visible: root.step === 3

                        ChoiceTile {
                            width: parent.width
                            text: root.kernelName(false) + "  (" + I18n.tr("recommended") + ")"
                            line: I18n.tr("Gets fixes for years and changes little. The right choice for most computers.")
                            selected: !root.newestKernel
                            onClicked: root.kernelChoice = "standard"
                        }
                        ChoiceTile {
                            width: parent.width
                            text: root.kernelName(true)
                            line: root.online
                                ? I18n.tr("For very new hardware. Downloads about 170 MB while you answer the other questions. The standard kernel stays in the boot menu.")
                                : I18n.tr("Needs the internet. Connect on the first page to choose it, or switch later in Settings.")
                            selected: root.newestKernel
                            enabled: root.online
                            onClicked: root.kernelChoice = "newest"
                        }
                    }

                    // ── STEP 4: ACCOUNT ────────────────────────────────────
                    Column {
                        width: parent.width
                        spacing: Tokens.s4
                        visible: root.step === 4

                        Card {
                            width: parent.width
                            label: I18n.tr("USERNAME")
                            FieldBox {
                                width: parent.width
                                placeholderText: "toren"
                                text: root.username
                                onTextEdited: root.username = text
                            }
                            Text {
                                visible: root.usernameProblem !== ""
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: root.usernameProblem
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                        }

                        Card {
                            width: parent.width
                            label: I18n.tr("COMPUTER NAME (HOSTNAME)")
                            FieldBox {
                                width: parent.width
                                placeholderText: "toren"
                                text: root.hostname
                                onTextEdited: root.hostname = text
                            }
                            Text {
                                visible: root.hostnameProblem !== ""
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: root.hostnameProblem
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                        }

                        Card {
                            width: parent.width
                            label: I18n.tr("PASSWORD")
                            SecretBox {
                                width: parent.width
                                placeholderText: I18n.tr("Enter password")
                                text: root.password
                                onTextEdited: root.password = text
                            }
                            SecretBox {
                                width: parent.width
                                placeholderText: I18n.tr("Confirm password")
                                text: root.passwordConfirm
                                onTextEdited: root.passwordConfirm = text
                            }
                            Text {
                                visible: root.capsLock
                                text: I18n.tr("Caps Lock is on.")
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                            Text {
                                visible: root.password.length > 0 && root.password !== root.passwordConfirm
                                text: I18n.tr("Passwords do not match.")
                                color: Tokens.alert; font.family: Tokens.ui; font.pixelSize: Tokens.fMicro
                            }
                        }
                    }

                    // ── STEP 5: REVIEW ─────────────────────────────────────
                    Column {
                        width: parent.width
                        spacing: Tokens.s4
                        visible: root.step === 5

                        Rectangle {
                            width: parent.width
                            height: summaryCol.implicitHeight + Tokens.s5 * 2
                            radius: 2
                            color: root.glass
                            border.width: Tokens.border
                            border.color: root.edge

                            Column {
                                id: summaryCol
                                anchors.fill: parent
                                anchors.margins: Tokens.s5
                                spacing: Tokens.s3

                                SummaryRow { visible: !root.reinstalling; label: I18n.tr("Locale / Keyboard"); value: root.locale + "  \u00b7  " + root.keymap }
                                SummaryRow { visible: !root.reinstalling; label: I18n.tr("Timezone"); value: root.timezone }
                                SummaryRow { visible: !root.reinstalling; label: I18n.tr("Time & Date Format"); value: root.formatLabel(root.timeFormats, root.timeFormat) + "  \u00b7  " + root.formatLabel(root.dateFormats, root.dateFormat) }
                                SummaryRow { visible: !root.reinstalling; label: I18n.tr("Target Drive"); value: root.selectedDiskText }
                                SummaryRow { label: I18n.tr("Mode"); value: root.reinstalling ? I18n.tr("Reinstall, keep my files") : root.installMode === "wipe" ? I18n.tr("Erase disk & clean install") : I18n.tr("Install alongside existing OS") }
                                SummaryRow {
                                    visible: root.installMode === "alongside" && root.shrinkInfo !== null
                                    label: I18n.tr("Make room")
                                    value: root.shrinkInfo ? I18n.tr("Shrink %1 to %2; Toren gets %3").arg(root.shrinkInfo.label || root.shrinkInfo.device).arg(root.gib(root.shrinkInfo.sizeMiB - root.shrinkTorenMiB)).arg(root.gib(root.shrinkTorenMiB)) : ""
                                }
                                SummaryRow {
                                    visible: root.installMode === "alongside" && root.probe !== null && !!root.probe.systems && root.probe.systems.length > 0
                                    label: I18n.tr("Boot menu")
                                    value: (root.probe && root.probe.systems) ? ["Toren Linux"].concat(root.probe.systems.map(function (x) { return x.name; })).join(", ") : ""
                                }
                                SummaryRow { visible: root.reinstalling; label: I18n.tr("Toren partition"); value: root.torenHere ? root.torenPart + " (" + root.gb(root.torenHere.size) + (root.torenHere.encrypted ? ", LUKS2" : "") + ", " + root.diskName(root.torenHere.disk) + ")" : "" }
                                SummaryRow { visible: root.reinstalling && root.leftAlone !== ""; label: I18n.tr("Not touched"); value: root.leftAlone }
                                SummaryRow { visible: root.reinstalling; label: I18n.tr("Accounts that stay"); value: root.oldReady ? root.oldToren.users.join(", ") : "" }
                                SummaryRow { visible: root.reinstalling; label: I18n.tr("Apps to install again"); value: root.keptApps.length === 0 ? I18n.tr("None") : String(root.keptApps.length) }
                                SummaryRow { visible: !root.reinstalling; label: I18n.tr("Filesystem"); value: root.filesystem + (root.encrypt ? " + LUKS2" : "") }
                                SummaryRow { label: I18n.tr("Linux kernel"); value: root.kernelName(root.newestKernel) }
                                SummaryRow { visible: !root.reinstalling; label: I18n.tr("User & Hostname"); value: root.username + "@" + root.hostname }
                            }
                        }

                        Rectangle {
                            visible: root.batteryLeft >= 0
                            width: parent.width
                            height: batteryLine.implicitHeight + Tokens.s4 * 2
                            radius: 2
                            color: root.glass
                            border.width: 1
                            border.color: root.edge
                            Rectangle { width: 2; height: parent.height; color: Tokens.sun }
                            Text {
                                id: batteryLine
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Tokens.s4 }
                                text: root.batteryText
                                color: Tokens.ink
                                font.family: Tokens.ui
                                font.pixelSize: Tokens.fSmall
                                wrapMode: Text.WordWrap
                            }
                        }

                        Rectangle {
                            visible: root.reinstalling
                            width: parent.width
                            height: keepLine.implicitHeight + Tokens.s4 * 2
                            radius: 2
                            color: root.glass
                            border.width: 1
                            border.color: root.edge
                            Rectangle { width: 2; height: parent.height; color: Tokens.sun }
                            Text {
                                id: keepLine
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Tokens.s4 }
                                text: I18n.tr("Nothing is erased. The new system is built beside the old one and takes its place at the end; if something goes wrong, the old one stays. It is kept for 30 days. A copy of important files elsewhere is still wise.")
                                color: Tokens.ink
                                font.family: Tokens.ui
                                font.pixelSize: Tokens.fSmall
                                wrapMode: Text.WordWrap
                            }
                        }

                        Rectangle {
                            visible: root.installMode === "wipe"
                            width: parent.width
                            height: warnText.implicitHeight + Tokens.s4 * 2
                            radius: 2
                            color: Qt.rgba(Tokens.alert.r, Tokens.alert.g, Tokens.alert.b, 0.12)
                            border.width: Tokens.border
                            border.color: Qt.rgba(Tokens.alert.r, Tokens.alert.g, Tokens.alert.b, 0.45)
                            Rectangle { width: 2; height: parent.height; color: Tokens.alert }

                            Text {
                                id: warnText
                                anchors.fill: parent
                                anchors.margins: Tokens.s4
                                text: I18n.tr("Warning: All existing partitions and data on %1 will be permanently erased.").arg(root.selectedDiskText)
                                color: Tokens.ink
                                font.family: Tokens.ui
                                font.pixelSize: Tokens.fSmall
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
            }
        }

        // ── STEP 6: INSTALLING ──────────────────────────────────────────────
        // The mask fills as the system is written.
        Item {
            id: working
            visible: root.step === root.installStep
            anchors { left: parent.left; right: parent.right; top: bars.bottom; bottom: footerBar.top; leftMargin: 40; rightMargin: 28; topMargin: 20 }
            readonly property bool failed: root.installDone && !root.installOk
            readonly property bool logShown: root.showLog || failed

            Mask {
                visible: !working.logShown
                width: root.width * 0.52
                height: width
                x: root.width * 0.765 - width / 2 - 40
                y: root.height / 2 - height * 0.500 - working.y + 8
                level: root.installProgress / 100
            }

            Column {
                width: parent.width * (working.logShown ? 0.36 : 0.5)
                anchors.verticalCenter: parent.verticalCenter
                spacing: 14
                Eyebrow { number: "06" }
                Title {
                    width: parent.width
                    text: working.failed ? I18n.tr("That did not work")
                        : (root.installOk ? I18n.tr("Toren is ready") : root.installProgress + "%")
                    font.pixelSize: root.installDone ? (working.logShown ? 48 : 80) : 132
                    font.letterSpacing: root.installDone ? -3 : -7
                }
                Text {
                    width: parent.width
                    text: root.installStatus
                    color: working.failed ? Tokens.alert : Tokens.ink
                    font.family: Tokens.ui
                    font.pixelSize: 19
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                }
                Text {
                    width: parent.width
                    text: root.installOk ? I18n.tr("It took %1. Take the USB stick out: the computer then restarts by itself.").arg(root.formatDuration(root.installElapsedSec))
                        : (working.failed ? I18n.tr("The details beside this say why. You can go back and try again.")
                        : root.formatDuration(root.installElapsedSec) + "   \u00b7   " + (root.batteryLeft >= 0 ? I18n.tr("On battery (%1%): plug in the charger now.").arg(root.batteryLeft) : I18n.tr("Keep the computer plugged in.")))
                    color: Tokens.inkDim
                    font.family: Tokens.ui
                    font.pixelSize: 16
                    wrapMode: Text.WordWrap
                }
                Row {
                    visible: working.failed
                    spacing: Tokens.s3
                    ActionBtn { text: I18n.tr("Save log"); onClicked: root.saveLog() }
                    ActionBtn { text: I18n.tr("Copy"); onClicked: { Quickshell.clipboardText = root.installLog; root.logNote = I18n.tr("Copied."); } }
                }
                Text {
                    visible: working.failed && root.logNote !== ""
                    width: parent.width
                    text: root.logNote
                    color: Tokens.ink
                    font.family: Tokens.ui
                    font.pixelSize: Tokens.fSmall
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                }
                ActionBtn {
                    visible: !working.failed
                    text: root.showLog ? I18n.tr("Hide details") : I18n.tr("Show details")
                    onClicked: root.showLog = !root.showLog
                }
            }

            Rectangle {
                visible: working.logShown
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                width: parent.width * 0.6
                radius: 2
                color: Qt.alpha(Tokens.paper, 0.8)
                border.width: 1
                border.color: root.edge
                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 16
                    clip: true
                    TextArea {
                        readOnly: true
                        text: root.installLog
                        color: Tokens.inkMuted
                        font.family: Tokens.mono
                        font.pixelSize: 12
                        wrapMode: TextArea.WrapAnywhere
                        background: null
                        // Keep the newest line in view
                        onTextChanged: cursorPosition = length
                    }
                }
            }
        }

        // ── bottom row ──────────────────────────────────────────────────────
        Item {
            id: footerBar
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 32; rightMargin: 32; bottomMargin: 10 }
            height: 72

            Row {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: Tokens.s4
                visible: root.step < root.installStep
                ActionBtn { text: I18n.tr("Try Toren Linux"); onClicked: Qt.quit() }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.width >= 1000
                    text: I18n.tr("Nothing is written to your drive until you hold the install button.")
                    color: Tokens.inkMuted
                    font.family: Tokens.ui
                    font.pixelSize: Tokens.fSmall
                }
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Tokens.s3
                ActionBtn {
                    visible: root.step < root.installStep
                    text: I18n.tr("Back")
                    onClicked: {
                        // The other questions are answered by the old system
                        if (root.reinstalling && root.step === root.reviewStep) root.step = 3;
                        else if (root.step === 0 || (root.reinstalling && root.step === 2)) root.hello = true;
                        else root.step -= 1;
                    }
                }
                ActionBtn {
                    visible: root.step < root.reviewStep
                    primary: true
                    enabled: root.canAdvance
                    text: I18n.tr("Continue")
                    onClicked: root.step = root.reinstalling && root.step === 3 ? root.reviewStep : root.step + 1
                }
                HoldBtn {
                    visible: root.step === root.reviewStep
                    enabled: root.canAdvance
                    text: root.reinstalling ? I18n.tr("Hold to reinstall") : root.installMode === "wipe" ? I18n.tr("Hold to erase and install") : I18n.tr("Hold to install")
                    onHeld: root.startInstall()
                }
                ActionBtn {
                    visible: root.step === root.installStep && root.installDone && !root.installOk
                    text: I18n.tr("Back to Review")
                    onClicked: root.step = root.reviewStep
                }
                ActionBtn {
                    visible: root.step === root.installStep && root.installDone && root.installOk
                    text: I18n.tr("Continue Testing")
                    onClicked: Qt.quit()
                }
                ActionBtn {
                    visible: root.step === root.installStep && root.installDone && root.installOk
                    primary: true
                    enabled: !root.restarting
                    text: root.restarting ? I18n.tr("Restarting…") : I18n.tr("Restart now")
                    onClicked: {
                        root.restarting = true;
                        restartFile.setText("restart\n");
                        rebootProc.running = true;
                    }
                }
            }
        }
    }

    // ── local reusable controls ─────────────────────────────────────────────
    // Toren's mask, filled from the chin up to `level`.
    component Mask: Item {
        id: mask
        property real level: 1
        // Where the drawing starts and ends inside the logo's empty border
        readonly property real from: 0.092
        readonly property real to: 0.908
        property real filled: level
        Behavior on filled { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }

        Image {
            id: shape
            anchors.fill: parent
            source: Qt.resolvedUrl("../assets/toren-logo.svg")
            sourceSize: Qt.size(1000, 1000)
            fillMode: Image.PreserveAspectFit
            visible: false
            layer.enabled: true
        }
        Rectangle {
            id: paint
            anchors.fill: parent
            visible: false
            layer.enabled: true
            gradient: Gradient {
                GradientStop { position: 0.15; color: Tokens.ink }
                GradientStop { position: 0.5; color: Tokens.sun }
                GradientStop { position: 0.95; color: Qt.alpha(Tokens.sun, 0.4) }
            }
        }
        // Kept as a picture, so filling only moves an edge
        Item {
            id: glow
            anchors.fill: parent
            layer.enabled: true
            opacity: 0.15 + 0.35 * mask.filled
            MultiEffect {
                anchors.fill: parent
                source: shape
                autoPaddingEnabled: false
                colorization: 1
                colorizationColor: Tokens.sun
                blurEnabled: true
                blur: 1
                blurMax: 64
                blurMultiplier: 1.4
            }
        }
        MultiEffect {
            anchors.fill: parent
            source: paint
            maskEnabled: true
            maskSource: shape
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
            opacity: 0.16
        }
        Item {
            readonly property real edgeY: mask.height * (mask.to - (mask.to - mask.from) * mask.filled)
            y: edgeY
            width: parent.width
            height: parent.height - edgeY
            clip: true
            MultiEffect {
                y: -parent.edgeY
                width: mask.width
                height: mask.height
                source: paint
                maskEnabled: true
                maskSource: shape
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
        }
    }

    component Title: Text {
        color: Tokens.ink
        font.family: Tokens.ui
        font.weight: Font.Black
        font.letterSpacing: -2
        lineHeight: 0.92
        wrapMode: Text.WordWrap
    }

    component Eyebrow: Row {
        property string number: ""
        spacing: 14
        Text { anchors.verticalCenter: parent.verticalCenter; text: parent.number; color: Tokens.sun; font.family: Tokens.mono; font.pixelSize: 15; font.weight: Font.Bold }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 54; height: 2; color: Tokens.sun }
        Text { anchors.verticalCenter: parent.verticalCenter; text: "TOREN"; color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: 13; font.weight: Font.Bold; font.letterSpacing: 5 }
    }

    // The four corner marks of whatever is chosen
    component Corners: Item {
        id: corners
        property int arm: 12
        anchors.fill: parent
        Repeater {
            model: 4
            Item {
                required property int index
                x: index % 2 ? corners.width - width : 0
                y: index > 1 ? corners.height - height : 0
                width: corners.arm
                height: corners.arm
                Rectangle { width: parent.width; height: 2; y: parent.index > 1 ? parent.height - 2 : 0; color: Tokens.sun }
                Rectangle { width: 2; height: parent.height; x: parent.index % 2 ? parent.width - 2 : 0; color: Tokens.sun }
            }
        }
    }

    // A drive drawn to scale: Toren's part lit, everything else dim
    component DriveMap: Column {
        id: map
        property var parts: []
        property string mine: ""
        readonly property real total: parts.reduce((n, p) => n + p.size, 0) || 1
        // A sliver still has to be seen, so each part gets this before the sharing out
        readonly property real room: width - parts.length * 9
        function wide(p) { return 6 + room * p.size / total; }
        spacing: 8
        Row {
            spacing: 3
            Repeater {
                model: map.parts
                Rectangle {
                    id: seg
                    required property var modelData
                    readonly property bool lit: modelData.part === map.mine
                    width: map.wide(modelData)
                    height: 22
                    color: lit ? Qt.alpha(Tokens.sun, 0.18) : Qt.alpha(Tokens.ink, 0.07)
                    border.width: 1
                    border.color: lit ? Tokens.sun : root.edge
                    clip: true
                    Row {
                        visible: seg.lit
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: 4
                        clip: true
                        Repeater {
                            model: Math.max(0, Math.floor((seg.width - 8) / 7))
                            Rectangle { width: 3; height: 14; color: Qt.alpha(Tokens.sun, 0.75) }
                        }
                    }
                }
            }
        }
        Row {
            spacing: 3
            Repeater {
                model: map.parts
                Column {
                    id: note
                    required property var modelData
                    readonly property bool lit: modelData.part === map.mine
                    width: map.wide(modelData)
                    spacing: 2
                    opacity: width > 90 ? 1 : 0
                    Text { width: parent.width; elide: Text.ElideRight; text: note.lit ? I18n.tr("TOREN, RENEWED") : I18n.tr("NOT TOUCHED"); color: note.lit ? Tokens.sun : Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: 10; font.letterSpacing: 1.5 }
                    Text { width: parent.width; elide: Text.ElideRight; text: note.modelData.part.replace("/dev/", "") + "  " + root.gb(note.modelData.size) + (note.modelData.fs ? "  " + note.modelData.fs : ""); color: note.lit ? Tokens.ink : Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fMicro }
                }
            }
        }
    }

    // A glass pane with a small heading
    component Card: Rectangle {
        id: card
        property string label: ""
        default property alias content: cardBody.data
        implicitHeight: cardBody.implicitHeight + 36
        radius: 2
        color: root.glass
        border.width: 1
        border.color: root.edge
        Column {
            id: cardBody
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
            spacing: Tokens.s3
            Row {
                width: parent.width
                spacing: 10
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 6; height: 6; color: Tokens.sun }
                Text { id: cardTitle; text: card.label; color: Tokens.inkDim; font.family: Tokens.mono; font.pixelSize: Tokens.fMicro; font.letterSpacing: 2 }
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Math.max(0, parent.width - cardTitle.width - 26); height: 1; color: root.edge }
            }
        }
    }

    // Anything that can be pressed, with the mouse or the keyboard
    component Press: Rectangle {
        id: press
        signal clicked()
        property string text: ""
        readonly property bool hovered: pressMa.containsMouse
        activeFocusOnTab: enabled
        opacity: enabled ? 1 : 0.4
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: if (enabled) clicked()
        Keys.onSpacePressed: clicked()
        Keys.onReturnPressed: clicked()
        Behavior on color { ColorAnimation { duration: 140 } }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            visible: press.activeFocus
            radius: press.radius + 3
            color: "transparent"
            border.width: 2
            border.color: Tokens.ink
        }
        MouseArea {
            id: pressMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: press.clicked()
        }
    }

    component ChoiceChip: Press {
        id: chip
        property bool selected: false
        implicitWidth: chipLbl.implicitWidth + 28
        implicitHeight: 36
        radius: 2
        color: selected ? Qt.alpha(Tokens.sun, 0.12) : (hovered ? root.glassLit : root.glass)
        border.width: 1
        border.color: selected ? Tokens.sun : root.edge
        Text {
            id: chipLbl
            anchors.centerIn: parent
            text: chip.text
            color: chip.selected ? Tokens.sun : Tokens.inkDim
            font.family: Tokens.mono
            font.pixelSize: Tokens.fSmall
        }
    }

    component ChoiceTile: Press {
        id: tile
        property string line: ""
        property bool selected: false
        implicitHeight: tileText.implicitHeight + 32
        radius: 2
        color: selected ? Qt.alpha(Tokens.sun, 0.06) : (hovered ? root.glassLit : root.glass)
        border.width: 1
        border.color: selected ? Qt.alpha(Tokens.sun, 0.45) : root.edge
        Corners { visible: tile.selected }
        Rectangle {
            x: 16
            y: 21
            width: 11
            height: 11
            color: "transparent"
            border.width: 1
            border.color: tile.selected ? Tokens.sun : Tokens.inkMuted
            Rectangle { visible: tile.selected; anchors.centerIn: parent; width: 5; height: 5; color: Tokens.sun }
        }
        Column {
            id: tileText
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 16; leftMargin: 40; rightMargin: 16 }
            spacing: 4
            Text { width: parent.width; text: tile.text; color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: 16; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
            Text { width: parent.width; text: tile.line; color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall; wrapMode: Text.WordWrap }
        }
    }

    component ActionBtn: Press {
        id: abtn
        property bool primary: false
        property bool big: false
        implicitWidth: abtnLbl.implicitWidth + (big ? 56 : 36)
        implicitHeight: big ? 54 : 42
        radius: 2
        color: primary ? (hovered ? Qt.lighter(Tokens.sun, 1.08) : Tokens.sun) : (hovered ? root.glassLit : root.glass)
        border.width: 1
        border.color: primary ? Tokens.sun : root.edge
        Text {
            id: abtnLbl
            anchors.centerIn: parent
            text: abtn.text
            color: abtn.primary ? Tokens.inkOnSun : Tokens.ink
            font.family: Tokens.ui
            font.pixelSize: abtn.big ? 18 : 15
            font.weight: Font.DemiBold
        }
    }

    component HoldWords: Text {
        required property Item target
        width: target.width
        height: target.height
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: target.text
        color: Tokens.ink
        font.family: Tokens.ui
        font.pixelSize: 15
        font.weight: Font.DemiBold
    }

    // Must be held for two seconds, with the mouse, a finger, Space or Enter;
    // letting go earlier does nothing.
    component HoldBtn: Rectangle {
        id: hold
        signal held()
        property string text: ""
        property real level: 0
        property bool keyDown: false
        readonly property bool down: enabled && visible && (holdMa.pressed && holdMa.containsMouse || keyDown && activeFocus)
        function assist(): void { keyDown = true; forceActiveFocus(); }
        onDownChanged: {
            drain.stop();
            fill.stop();
            if (down) fill.start(); else drain.start();
        }
        NumberAnimation { id: fill; target: hold; property: "level"; from: 0; to: 1; duration: 2000; onFinished: { hold.keyDown = false; hold.held(); } }
        NumberAnimation { id: drain; target: hold; property: "level"; to: 0; duration: 200 }

        implicitWidth: holdSize.width + 48
        implicitHeight: 42
        radius: 2
        opacity: enabled ? 1 : 0.4
        color: Qt.alpha(Tokens.sun, 0.22)
        border.width: activeFocus ? 2 : 1
        border.color: activeFocus ? Tokens.ink : Tokens.sun
        activeFocusOnTab: enabled
        Accessible.role: Accessible.Button
        Accessible.name: text
        // A screen reader cannot hold: it starts the two seconds, Escape stops them
        Accessible.onPressAction: if (enabled) assist()
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) keyDown = false;
            else if (event.key !== Qt.Key_Space && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter) return;
            else if (!event.isAutoRepeat) keyDown = true;
            event.accepted = true;
        }
        Keys.onReleased: event => { if (!event.isAutoRepeat) keyDown = false; }

        TextMetrics { id: holdSize; text: hold.text; font.family: Tokens.ui; font.pixelSize: 15; font.weight: Font.DemiBold }
        HoldWords { target: hold }
        // The filled part has its own words, dark on the accent colour
        Item {
            width: parent.width * hold.level
            height: parent.height
            clip: true
            Rectangle { width: hold.width; height: hold.height; radius: hold.radius; color: Tokens.sun }
            HoldWords { target: hold; color: Tokens.inkOnSun }
        }
        MouseArea { id: holdMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor }
    }

    // A password: hidden until the eye is pressed, and it notices Caps Lock.
    component SecretBox: FieldBox {
        id: secret
        echoMode: root.showSecrets ? TextInput.Normal : TextInput.Password
        inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
        rightPadding: 52
        // A letter's case against Shift tells; the Caps Lock key itself then
        // changes it. No other way works in every session.
        Keys.onPressed: event => {
            if (event.key === Qt.Key_CapsLock) { if (!event.isAutoRepeat) root.capsLock = !root.capsLock; }
            else if (/^[a-zA-Z]$/.test(event.text))
                root.capsLock = (event.text === event.text.toUpperCase()) !== ((event.modifiers & Qt.ShiftModifier) !== 0);
            event.accepted = false;
        }
        Press {
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            width: 36
            height: 34
            radius: 2
            color: hovered ? root.glassLit : "transparent"
            text: root.showSecrets ? I18n.tr("Hide password") : I18n.tr("Show password")
            onClicked: root.showSecrets = !root.showSecrets
            Text { anchors.centerIn: parent; text: root.showSecrets ? "visibility_off" : "visibility"; color: Tokens.inkDim; font.family: "Material Symbols Rounded"; font.pixelSize: 20 }
        }
    }

    component FieldBox: TextField {
        id: field
        color: Tokens.ink
        placeholderTextColor: Tokens.inkFaint
        font.family: Tokens.ui
        font.pixelSize: 15
        leftPadding: 16
        rightPadding: 16
        implicitHeight: 46
        background: Rectangle {
            radius: 2
            color: Qt.alpha(Tokens.paper, 0.45)
            border.width: 1
            border.color: field.activeFocus ? Qt.alpha(Tokens.sun, 0.45) : root.edge
            Rectangle { visible: field.activeFocus; anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 2; color: Tokens.sun }
        }
    }

    component SummaryRow: Row {
        property string label: ""
        property string value: ""
        width: parent.width
        Text {
            width: 170
            text: parent.label
            color: Tokens.inkMuted
            font.family: Tokens.ui
            font.pixelSize: Tokens.fSmall
        }
        Text {
            width: parent.width - 170
            text: parent.value
            color: Tokens.ink
            font.family: Tokens.mono
            font.pixelSize: Tokens.fSmall
            elide: Text.ElideRight
        }
    }
}
