pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons

// The Machine page. Real hardware, not the shared config store, so it is
// full-bleed and draws its own head. Backed by `toren-hubd gpu` (render mode,
// per-session GPU tuning) and `toren-hubd cpu` (persistent CPU
// power-profile definitions + battery), each capability-gated so a knob appears
// only where the machine exposes it.
//
// GPU tuning is per session: runtime sysfs / nvidia-smi state, gone on reboot.
// CPU profiles persist to power.json and toren-power re-applies them after
// power-profiles-daemon switches; boost and PPT/TDP are omitted because the
// firmware governs them on this hardware.
Item {
    id: pg

    property var hub
    readonly property bool fullBleed: true
    readonly property bool previewDirty: false

    // passthrough dossier + render mode (unchanged backend)
    property var caps: ({})
    property string mode: "hybrid"
    property string capsError: ""
    property string modeWarn: ""
    // hardware display-routing switch (the MUX): which GPU the built-in panel
    // is physically wired to. Empty when the machine has no knob.
    property var mux: ({})
    property string muxError: ""

    // tuning + presets
    property var tune: []
    property var presets: []
    property bool showAdvanced: false
    property bool namingPreset: false
    property string tuneError: ""

    // cpu power-profile programmer + battery, fronted by `toren-hubd cpu` (which
    // wraps toren-power). Empty when the backend or machine offers nothing, so
    // the sections hide rather than render an empty frame.
    property var cpu: []
    property var cpuProfiles: []
    property string cpuActive: ""
    property string cpuProfile: ""
    property string cpuError: ""

    // A verb with no backend on this machine answers {"available":false,
    // "reason":"..."} rather than failing. The reason is kept per verb so the page
    // can say what is missing instead of showing a card with nothing in it.
    property var unavail: ({})
    function unavailReason(verb) { return pg.unavail[verb] || ""; }
    function setUnavail(verb, reason) {
        var u = {};
        for (var k in pg.unavail)
            if (k !== verb) u[k] = pg.unavail[k];
        if (reason !== null)
            u[verb] = reason || I18n.tr("no backend for it on this machine");
        pg.unavail = u;
    }
    // Parses a verb's answer. Returns the value, or null when the verb said it is
    // unavailable (its reason is recorded) or answered something unreadable.
    function answer(verb, text) {
        var o = null;
        try { o = JSON.parse(text); } catch (e) { return null; }
        if (o && !Array.isArray(o) && o.available === false) {
            pg.setUnavail(verb, o.reason);
            return null;
        }
        pg.setUnavail(verb, null);
        return o;
    }
    // The CPU power cards need toren-power, which Toren has not built yet
    // (toren-hubd/CONTRACT.md), so their absence says nothing about this machine
    // and is not listed: the cards are left out and nothing else is said.
    readonly property var unlistedUnavail: ["cpu", "cpuprofile"]
    readonly property var unavailReasons: {
        var seen = {}, out = [];
        for (var k in pg.unavail) {
            if (pg.unlistedUnavail.indexOf(k) >= 0)
                continue;
            var r = pg.unavail[k];
            if (r && !seen[r]) { seen[r] = true; out.push(r); }
        }
        return out;
    }

    // live telemetry for the render GPU (self-contained poll). liveAsleep is not
    // a failure: a runtime-suspended discrete GPU is reported rather than probed,
    // because nvidia-smi would wake it out of D3 (about 10 W on a hybrid laptop)
    // and this page polls every 2s, so a page left open would pin the card awake
    // and hide the very saving it is reporting on.
    property int liveTemp: 0
    property int liveUtil: 0
    property bool liveOk: false
    property bool liveAsleep: false

    readonly property var renderGpu: {
        var p = pg.caps.passthrough, h = pg.caps.host;
        if (p && p.drivesDisplay)
            return p;
        if (h && h.drivesDisplay)
            return h;
        return h || p || null;
    }
    readonly property string renderName: pg.renderGpu ? pg.renderGpu.model : I18n.tr("your GPU")
    readonly property string dgpuName: pg.caps.passthrough ? pg.caps.passthrough.model : I18n.tr("the discrete GPU")

    readonly property bool capsLoaded: pg.caps.verdict !== undefined

    readonly property var safeTune: (pg.tune || []).filter(t => t.risk === "safe")
    readonly property var advTune: (pg.tune || []).filter(t => t.risk === "advanced")
    readonly property var cpuTune: (pg.cpu || []).filter(t => t.gpu === "cpu")
    readonly property var batteryTune: (pg.cpu || []).filter(t => t.gpu === "battery")
    readonly property string thermalNow: {
        var t = (pg.tune || []).find(x => x.id === "thermal");
        return t ? t.value : "";
    }
    readonly property string statusLine: {
        var s = I18n.tr("%1 renders here").arg(pg.renderName);
        if (pg.liveOk)
            s += "  ·  " + pg.liveTemp + "°C  ·  " + pg.liveUtil + I18n.tr("% GPU");
        else if (pg.liveAsleep)
            s += "  ·  " + I18n.tr("suspended, drawing no power");
        if (pg.thermalNow !== "")
            s += "  ·  " + I18n.tr(pg.thermalNow);
        return s;
    }

    // short role tag for a gpu slot, so a tuning row reads "dGPU · Power limit".
    function tag(gpu) {
        if (gpu === "idle")
            return "";
        if (gpu === "cpu")
            return "CPU";
        if (gpu === "battery")
            return I18n.tr("Battery");
        if (gpu === "platform")
            return I18n.tr("Chassis");
        if (pg.caps.passthrough && gpu === pg.caps.passthrough.slot)
            return "dGPU";
        if (pg.caps.host && gpu === pg.caps.host.slot)
            return "iGPU";
        return "GPU";
    }

    // The card's own driver, from toren-gpu-driver: offered in a notification
    // after the installation, and here for whoever missed or closed that.
    property var drv: ({})
    property string drvError: ""
    readonly property string drvState: pg.drv.state || ""
    readonly property bool drvBusy: pg.drvState === "installing" || drvRun.running
    Process {
        id: drvGet
        command: ["toren-gpu-driver", "status"]
        stdout: StdioCollector {
            onStreamFinished: { try { pg.drv = JSON.parse(this.text); } catch (e) { pg.drv = ({}); } }
        }
    }
    Process {
        id: drvRun
        stderr: StdioCollector { id: drvErr }
        onExited: (code) => {
            // 126: the password window was closed
            pg.drvError = code === 0 || code === 126 ? "" : drvErr.text.trim().split("\n").pop();
            drvGet.running = true;
        }
    }
    Timer { interval: 2000; repeat: true; running: pg.drvBusy; onTriggered: drvGet.running = true }
    function drvAct(verb) {
        pg.drvError = "";
        drvRun.command = ["pkexec", "toren-gpu-driver", verb];
        drvRun.running = true;
    }

    function reload() {
        drvGet.running = true;
        pg.capsError = "";
        capsProc.running = true;
        modeProc.running = true;
        tuneProc.running = true;
        presetProc.running = true;
        cpuActiveProc.running = true;
        muxProc.running = true;
        powerModeGet.running = true;
    }

    // Power mode: Performance / Balanced / Eco, through `toren power profile`,
    // which hands the switch to toren-sysd (root, no password) and sets the
    // CPU governor, energy preference and the firmware's platform profile.
    property string powerMode: ""        // performance | balanced | battery
    property string powerModeError: ""
    readonly property var powerModeLabels: ({ "performance": "Performance", "balanced": "Balanced", "battery": "Eco" })
    Process {
        id: powerModeGet
        command: ["toren", "power", "profile"]
        stdout: StdioCollector {
            onStreamFinished: pg.powerMode = this.text.trim()
        }
    }
    Process {
        id: powerModeSet
        stderr: StdioCollector {
            onStreamFinished: pg.powerModeError = this.text.trim().split("\n")[0]
        }
        onExited: (code) => {
            if (code === 0) pg.powerModeError = "";
            powerModeGet.running = true;
        }
    }
    function setPowerMode(label) {
        var key = label === "Eco" ? "battery" : label.toLowerCase();
        pg.powerMode = key;
        powerModeSet.command = ["toren", "power", "profile", key];
        powerModeSet.running = true;
    }
    function reloadTune() {
        tuneProc.running = true;
        presetProc.running = true;
    }
    function reloadCpu() {
        cpuCapsProc.command = ["toren-hubd", "cpu", "caps", pg.cpuProfile];
        cpuCapsProc.running = true;
    }
    function editProfile(name) {
        pg.cpuProfile = name;
        pg.reloadCpu();
    }
    function cpuSet(scope, id, value) {
        pg.cpuError = "";
        cpuSetProc.command = ["toren-hubd", "cpu", "set", scope, id, "" + value];
        cpuSetProc.running = true;
    }
    function setMode(m) {
        pg.modeWarn = "";
        modeSetProc.command = ["toren-hubd", "gpu", "mode", "set", m];
        modeSetProc.running = true;
    }
    function setMux(m) {
        pg.muxError = "";
        muxSetProc.command = ["toren-hubd", "gpu", "mux", "set", m];
        muxSetProc.running = true;
    }
    function cpuSwitch(name) {
        pg.cpuError = "";
        cpuSwitchProc.command = ["toren-hubd", "cpu", "switch", name];
        cpuSwitchProc.running = true;
    }
    function tuneSet(gpu, id, value) {
        pg.tuneError = "";
        tuneSetProc.command = ["toren-hubd", "gpu", "tune", "set", gpu, id, "" + value];
        tuneSetProc.running = true;
    }
    function tuneReset() {
        pg.tuneError = "";
        tuneSetProc.command = ["toren-hubd", "gpu", "tune", "reset"];
        tuneSetProc.running = true;
    }
    function applyPreset(name) {
        pg.tuneError = "";
        tuneSetProc.command = ["toren-hubd", "gpu", "tune", "preset", "apply", name];
        tuneSetProc.running = true;
    }
    function savePreset(name) {
        if (name.trim() === "")
            return;
        pg.namingPreset = false;
        presetSaveProc.command = ["toren-hubd", "gpu", "tune", "preset", "save", name.trim()];
        presetSaveProc.running = true;
    }
    function deletePreset(name) {
        presetSaveProc.command = ["toren-hubd", "gpu", "tune", "preset", "delete", name];
        presetSaveProc.running = true;
    }
    function modeLabel(m) { return m.length ? m.charAt(0).toUpperCase() + m.slice(1) : ""; }

    Component.onCompleted: pg.reload()

    // ── backends ─────────────────────────────────────────────────────────────
    Process {
        id: capsProc
        command: ["toren-hubd", "gpu", "caps"]
        stdout: StdioCollector { id: capsOut }
        stderr: StdioCollector { id: capsErr }
        onExited: (code) => {
            if (code === 0) {
                var o = pg.answer("caps", capsOut.text);
                if (o !== null) {
                    pg.caps = o;
                    pg.capsError = "";
                } else {
                    pg.caps = ({});
                    pg.capsError = "";
                }
                return;
            }
            pg.capsError = capsErr.text.trim() || ("toren-hubd gpu caps exited " + code);
        }
    }
    Process {
        id: modeProc
        command: ["toren-hubd", "gpu", "mode", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                var o = pg.answer("mode", this.text);
                if (o && typeof o.mode === "string") pg.mode = o.mode;
            }
        }
    }
    Process {
        id: tuneProc
        command: ["toren-hubd", "gpu", "tune", "caps"]
        stderr: StdioCollector { id: tuneErr }
        onExited: (code) => {
            var why = tuneErr.text.trim().split("\n")[0];
            if (code !== 0 && why !== "")
                pg.setUnavail("tune", why);
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var o = pg.answer("tune", this.text);
                pg.tune = Array.isArray(o) ? o : [];
            }
        }
    }
    Process {
        id: presetProc
        command: ["toren-hubd", "gpu", "tune", "preset", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var o = pg.answer("presets", this.text);
                pg.presets = Array.isArray(o) ? o : [];
            }
        }
    }
    Process {
        id: modeSetProc
        stdout: StdioCollector { onStreamFinished: pg.reload() }
        stderr: StdioCollector {
            onStreamFinished: {
                var e = this.text.trim();
                if (e.length > 0) pg.modeWarn = e;
            }
        }
    }
    Process {
        id: muxProc
        command: ["toren-hubd", "gpu", "mux", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                var o = pg.answer("mux", this.text);
                pg.mux = (o && !Array.isArray(o)) ? o : ({});
            }
        }
    }
    Process {
        id: muxSetProc
        stdout: StdioCollector {
            onStreamFinished: {
                try { pg.mux = JSON.parse(this.text) || pg.mux; } catch (e) {}
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var e = this.text.trim();
                if (e.length > 0) pg.muxError = e;
            }
        }
    }
    Process {
        id: tuneSetProc
        stdout: StdioCollector { onStreamFinished: pg.reloadTune() }
        stderr: StdioCollector {
            onStreamFinished: {
                var e = this.text.trim();
                if (e.length > 0) pg.tuneError = e;
            }
        }
    }
    Process {
        id: presetSaveProc
        stdout: StdioCollector { onStreamFinished: pg.reloadTune() }
        stderr: StdioCollector {
            onStreamFinished: {
                var e = this.text.trim();
                if (e.length > 0) pg.tuneError = e;
            }
        }
    }
    Process {
        id: cpuActiveProc
        command: ["toren-hubd", "cpu", "active"]
        stderr: StdioCollector { id: cpuActiveErr }
        onExited: (code) => {
            var why = cpuActiveErr.text.trim().split("\n")[0];
            if (code !== 0 && why !== "")
                pg.setUnavail("cpu", why);
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var j = pg.answer("cpu", this.text);
                if (!j || Array.isArray(j)) {
                    pg.cpu = [];
                    pg.cpuProfiles = [];
                    return;
                }
                pg.cpuActive = j.activeProfile || "";
                pg.cpuProfiles = j.profiles || [];
                if (pg.cpuProfile === "")
                    pg.cpuProfile = pg.cpuActive || (pg.cpuProfiles[0] || "");
                pg.reloadCpu();
            }
        }
    }
    Process {
        id: cpuCapsProc
        stdout: StdioCollector {
            onStreamFinished: {
                var o = pg.answer("cpuprofile", this.text);
                pg.cpu = Array.isArray(o) ? o : [];
            }
        }
    }
    Process {
        id: cpuSetProc
        stdout: StdioCollector { onStreamFinished: pg.reloadCpu() }
        stderr: StdioCollector {
            onStreamFinished: {
                var e = this.text.trim();
                if (e.length > 0) pg.cpuError = e;
            }
        }
    }
    Process {
        id: cpuSwitchProc
        stdout: StdioCollector { onStreamFinished: cpuActiveProc.running = true }
        stderr: StdioCollector {
            onStreamFinished: {
                var e = this.text.trim();
                if (e.length > 0) pg.cpuError = e;
            }
        }
    }
    // live temperature + utilisation for the render GPU: nvidia-smi first, then
    // the first amdgpu card's sysfs, so it degrades on any hardware.
    Process {
        id: liveProc
        command: ["bash", "-c", `
for st in /sys/bus/pci/drivers/nvidia/*/power/runtime_status; do
  [ -r "$st" ] || continue
  IFS= read -r s < "$st"
  [ "$s" = suspended ] && { echo asleep; exit 0; }
  break
done
g=$(nvidia-smi --query-gpu=temperature.gpu,utilization.gpu --format=csv,noheader,nounits 2>/dev/null | head -1)
if [ -n "$g" ]; then echo "$g" | tr ',' ' '; exit 0; fi
for d in /sys/class/drm/card*/device; do
  [ -r "$d/gpu_busy_percent" ] || continue
  u=$(cat "$d/gpu_busy_percent" 2>/dev/null)
  t=$(cat "$d"/hwmon/hwmon*/temp1_input 2>/dev/null | head -1)
  echo "$((t/1000)) $u"; exit 0
done
`]
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = this.text.trim();
                if (raw === "asleep") {
                    pg.liveAsleep = true;
                    pg.liveOk = false;
                    return;
                }
                var p = raw.split(/\s+/);
                if (p.length >= 2) {
                    pg.liveAsleep = false;
                    pg.liveTemp = parseInt(p[0]) || 0;
                    pg.liveUtil = parseInt(p[1]) || 0;
                    pg.liveOk = true;
                }
            }
        }
    }
    Timer {
        interval: 2000; repeat: true; running: pg.visible
        triggeredOnStart: true
        onTriggered: liveProc.running = true
    }

    // ── one tuning knob as a SettingRow, control chosen from its kind ──────────
    component TuneCell: SettingRow {
        id: tc
        property var tunable: ({})
        property string scope: ""      // non-empty routes writes through `toren-hubd cpu set <scope>`
        readonly property string knd: tc.tunable.kind || ""
        readonly property int optCount: (tc.tunable.options || []).length

        // a cpu/battery row carries a scope and persists via `cpu set`; a gpu
        // row has none and writes live via `gpu tune`.
        function apply(v) {
            if (tc.scope !== "")
                pg.cpuSet(tc.scope, tc.tunable.id, v);
            else
                pg.tuneSet(tc.tunable.gpu, tc.tunable.id, v);
        }

        anchors.left: parent.left
        anchors.right: parent.right
        // A two-option segment normally sits inline, but long option words
        // ("performance"/"powersave") overflow that width and wrap into the next
        // row, so give any long-labelled segment its own band.
        readonly property bool wideOpts: (tc.tunable.options || []).some(o => String(o).length > 8)
        block: tc.knd === "segment" && (tc.optCount >= 3 || tc.wideOpts)
        controlWidth: tc.knd === "toggle" ? 54
            : tc.knd === "stepper" ? 58
            : (tc.knd === "slider" ? Math.min(240, Math.max(160, Math.round(tc.width * 0.34)))
            : Math.max(120, 62 * Math.max(2, tc.optCount)))
        label: (pg.tag(tc.tunable.gpu) !== "" ? pg.tag(tc.tunable.gpu) + " · " : "") + I18n.tr(tc.tunable.label || "")
        unit: tc.tunable.unit || ""
        value: (tc.knd === "slider" || tc.knd === "stepper") ? String(Math.round(tc.tunable.current || 0)) : ""
        desc: (tc.tunable.desc && tc.tunable.desc !== "") ? I18n.tr(tc.tunable.desc)
            : (tc.tunable.risk === "advanced" ? I18n.tr("Advanced · per session, can misbehave") : I18n.tr("Applies now, resets on reboot"))
        source: tc.tunable.src || ""
        changed: false

        Loader {
            anchors.fill: parent
            sourceComponent: tc.knd === "toggle" ? swC : tc.knd === "stepper" ? stepC : (tc.knd === "slider" ? slidC : segC)
        }
        Component {
            id: swC
            Sw {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                on: tc.tunable.value === "on"
                onToggled: (v) => tc.apply(v ? "on" : "off")
            }
        }
        Component {
            id: slidC
            Slid {
                anchors.fill: parent
                from: tc.tunable.min || 0
                to: tc.tunable.max || 1
                value: tc.tunable.current || 0
                onModified: (v) => tc.apply(String(Math.round(v)))
            }
        }
        Component {
            id: segC
            Seg {
                anchors.left: parent.left; anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                options: tc.tunable.options || []
                current: tc.tunable.value
                onChose: (k) => tc.apply(k)
            }
        }
        Component {
            id: stepC
            Step {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                from: tc.tunable.min || 0
                to: tc.tunable.max || 60
                stepBy: tc.tunable.stepBy || 1
                value: tc.tunable.current || 0
                onModified: (v) => tc.apply(String(Math.round(v)))
            }
        }
    }

    // ── head ───────────────────────────────────────────────────────────────────
    Column {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        anchors.leftMargin: Tokens.s6
        anchors.rightMargin: Tokens.s6
        anchors.topMargin: Tokens.cards ? 0 : Tokens.s6
        // the register row sits off the title: a rule over a 32px
        // title needs more than the gap between two lines of body text
        spacing: Tokens.s3

        Row {
            visible: !Tokens.cards   // the card look has no eyebrow line
            // the register row holds a fixed box, so the rule and the seal keep
            // their distance from the title on every page
            height: Tokens.s5
            spacing: Tokens.s2
            Rectangle { width: 16; height: 1; color: Tokens.ink; anchors.verticalCenter: parent.verticalCenter }
            Image {
                width: 12; height: 12
                anchors.verticalCenter: parent.verticalCenter
                source: Qt.resolvedUrl("../../assets/toren-logo-on-dark.svg")
                sourceSize.width: 24; sourceSize.height: 24
                fillMode: Image.PreserveAspectFit
                smooth: true
            }
            Text {
                text: I18n.tr("DEVICES"); color: Tokens.inkMuted; font.family: Tokens.ui
                font.pixelSize: 9; font.weight: Font.Medium; font.letterSpacing: Tokens.trackMark
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Text {
            text: I18n.tr("Graphics & Power"); color: Tokens.ink
            font.family: Tokens.display; font.pixelSize: Tokens.fTitle
        }
        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("Power profiles, graphics tuning, and which GPU renders the desktop.")
            color: Tokens.inkMuted; font.family: Tokens.ui
            font.pixelSize: Tokens.fBody; wrapMode: Text.WordWrap
        }
        // live status line: one glance at what is happening right now.
        Text {
            text: pg.statusLine
            color: Tokens.inkDim; font.family: Tokens.ui
            font.pixelSize: Tokens.fSmall; font.weight: Font.Medium
        }
    }

    // ── content: one full-width scrolling column above the render hero ─────────
    Item {
        id: below
        anchors {
            left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom
            leftMargin: Tokens.s6; rightMargin: Tokens.s6; topMargin: Tokens.s5; bottomMargin: Tokens.s6
        }

        Flickable {
            id: gfx
            anchors {
                left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom
                bottomMargin: Tokens.s5
            }
            contentWidth: width
            contentHeight: Math.max(gfxCol.height, height)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
            WheelScroll { }

            CardColumns {
                id: gfxCol
                // a body of cards fills the measure and splits into balanced columns
                width: gfx.width - Tokens.s3
                spacing: Tokens.s5
                fillTo: gfx.height

                // gpu caps failed: surface it up top; the sections below still
                // render from whatever partial payload arrived.
                Column {
                    visible: pg.capsError !== ""
                    width: gfxCol.colWidth; spacing: Tokens.s3
                    Text {
                        width: parent.width; wrapMode: Text.WordWrap
                        text: I18n.tr("Couldn't read your graphics hardware.")
                        color: Tokens.ink; font.family: Tokens.ui
                        font.pixelSize: Tokens.fBody; font.weight: Font.DemiBold
                    }
                    Text {
                        width: parent.width; wrapMode: Text.WordWrap
                        text: pg.capsError
                        color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fMicro
                    }
                    Btn { text: I18n.tr("Retry"); primary: true; onAct: pg.reload() }
                }

                // what this machine has no backend for, said once and in the
                // backend's own words; the cards that need it stay out of the page.
                SettingCard {
                    width: gfxCol.colWidth
                    visible: pg.unavailReasons.length > 0
                    title: I18n.tr("NOT AVAILABLE HERE")

                    Repeater {
                        model: pg.unavailReasons
                        delegate: Text {
                            required property var modelData
                            width: parent.width
                            leftPadding: Tokens.s4; rightPadding: Tokens.s4
                            topPadding: Tokens.s3; bottomPadding: Tokens.s3
                            wrapMode: Text.WordWrap
                            text: I18n.tr("Not available: %1").arg(modelData)
                            color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                        }
                    }
                }

                // ── GRAPHICS DRIVER ──
                SettingCard {
                    width: gfxCol.colWidth
                    visible: pg.drvState !== "" && pg.drvState !== "none"
                    title: I18n.tr("GRAPHICS DRIVER")

                    Column {
                        width: parent.width
                        padding: Tokens.s4
                        spacing: Tokens.s3
                        Text {
                            width: parent.width - Tokens.s4 * 2
                            wrapMode: Text.WordWrap
                            text: pg.drv.card || ""
                            color: Tokens.ink; font.family: Tokens.ui
                            font.pixelSize: Tokens.fBody; font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width - Tokens.s4 * 2
                            wrapMode: Text.WordWrap
                            color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            text: pg.drvBusy ? (pg.drv.message ? I18n.tr(pg.drv.message) + "..." : I18n.tr("Working. This takes a few minutes."))
                                : pg.drvState === "builtin" ? I18n.tr("Its driver is part of Toren. There is nothing to install.")
                                : pg.drvState === "active" ? I18n.tr("Runs on NVIDIA's own driver.")
                                : pg.drvState === "restart" ? I18n.tr("The driver is installed. Restart the computer to use it.")
                                : pg.drvState === "notloaded" ? I18n.tr("The driver is installed, but it did not start. You can put the basic driver back.")
                                : pg.drvState === "old" ? I18n.tr("NVIDIA's drivers for a card of this age do not work well with this desktop, so it stays on the basic driver.")
                                : pg.drvState === "nodriver" ? I18n.tr("This system has no driver for it yet. An update may bring one.")
                                : pg.drvState === "failed" ? I18n.tr("The last try did not work, and the basic driver is still in use: %1").arg(pg.drv.message)
                                : I18n.tr("Runs on a basic driver. NVIDIA's own driver makes games and 3D apps much faster. A few hundred MB are downloaded, a snapshot is made first, and you restart at the end.")
                        }
                        Text {
                            visible: pg.drvError !== "" && !pg.drvBusy && pg.drvState !== "failed"
                            width: parent.width - Tokens.s4 * 2
                            wrapMode: Text.WordWrap
                            text: pg.drvError
                            color: Tokens.alert; font.family: Tokens.mono; font.pixelSize: Tokens.fMicro
                        }
                        Btn {
                            visible: !pg.drvBusy && (pg.drvState === "offer" || pg.drvState === "failed")
                            primary: true
                            text: pg.drvState === "failed" ? I18n.tr("Try again") : I18n.tr("Install the driver")
                            onAct: pg.drvAct("install")
                        }
                        Btn {
                            visible: !pg.drvBusy && (pg.drvState === "notloaded" || pg.drvState === "active" || pg.drvState === "restart")
                            text: I18n.tr("Go back to the basic driver")
                            onAct: pg.drvAct("remove")
                        }
                    }
                }

                // ── POWER MODE ──
                SettingCard {
                    width: gfxCol.colWidth
                    title: I18n.tr("POWER MODE")

                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        block: true
                        label: I18n.tr("Power mode")
                        desc: I18n.tr("Performance runs the CPU flat out, Balanced is the everyday choice, Eco saves battery and runs cooler. Applies at once.")
                        Seg {
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            options: ["Performance", "Balanced", "Eco"]
                            current: pg.powerModeLabels[pg.powerMode] || ""
                            onChose: (label) => pg.setPowerMode(label)
                        }
                    }
                    Text {
                        visible: pg.powerModeError !== ""
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s2; bottomPadding: Tokens.s3
                        wrapMode: Text.WordWrap
                        text: pg.powerModeError
                        color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fMicro
                    }
                }

                // ── Toren RENDERS ON ──
                SettingCard {
                    width: gfxCol.colWidth
                    title: I18n.tr("TOREN RENDERS ON")
                    // Hybrid/Performance/Passthrough only mean something with a
                    // second GPU to switch between; a single-GPU box always renders
                    // on its one GPU, so hide the switcher rather than lock it.
                    visible: !!(pg.caps && pg.caps.host && pg.caps.passthrough)

                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        block: true
                        label: I18n.tr("Graphics mode")
                        desc: I18n.tr("Software choice: which GPU renders the desktop. Takes effect on your next login.")
                        Seg {
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            options: ["Hybrid", "Performance"]
                            current: pg.modeLabel(pg.mode)
                            onChose: (label) => pg.setMode(label.toLowerCase())
                        }
                    }

                    // what the chosen mode means, spelled out beneath the control.
                    Text {
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s2; bottomPadding: Tokens.s3
                        wrapMode: Text.WordWrap
                        text: pg.mode === "hybrid"
                            ? I18n.tr("Hybrid keeps the built-in GPU primary for battery; apps can still use %1 on demand.").arg(pg.dgpuName)
                            : (pg.caps.chassis === "laptop" && pg.mux.capable
                                    ? I18n.tr("Performance pins %1 as primary, so video decode and GPU work leave the CPU's heat budget. This laptop has a display-routing switch: set it to Discrete below and reboot to move the screen to %1, for the full effect.").arg(pg.dgpuName)
                                    : I18n.tr("Performance pins %1 as primary: fastest, more power draw.").arg(pg.dgpuName))
                        color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                    }

                    // The hardware display-routing switch, where the firmware has
                    // one: which GPU the built-in panel is physically wired to.
                    SettingRow {
                        visible: !!(pg.mux.capable)
                        anchors.left: parent.left; anchors.right: parent.right
                        block: true
                        label: I18n.tr("Display wired to")
                        desc: I18n.tr("Hardware (GPU Mode / MUX / Optimus): which GPU drives the screen. Reboot to apply.")
                        Seg {
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            options: ["Hybrid", "Discrete"]
                            current: pg.modeLabel(pg.mux.mode || "")
                            onChose: (label) => pg.setMux(label.toLowerCase())
                        }
                    }
                    Text {
                        visible: !!(pg.mux.capable && pg.mux.reboot_pending)
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s2; bottomPadding: Tokens.s3
                        wrapMode: Text.WordWrap
                        text: I18n.tr("Reboot to move the display.");
                        color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                    }
                    Text {
                        visible: pg.muxError !== ""
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s2; bottomPadding: Tokens.s3
                        wrapMode: Text.WordWrap
                        text: pg.muxError
                        color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fMicro
                    }
                    // mode-set warning: a bordered plate, only when the backend complains.
                    Item {
                        visible: pg.modeWarn !== ""
                        width: parent.width
                        height: visible ? modeWarnPlate.height + Tokens.s3 : 0
                        Rectangle {
                            id: modeWarnPlate
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            anchors.leftMargin: Tokens.s4; anchors.rightMargin: Tokens.s4
                            height: modeWarnText.implicitHeight + Tokens.s3 * 2
                            radius: Tokens.radius; color: "transparent"
                            border.width: Tokens.border; border.color: Tokens.lineStrong
                            Text {
                                id: modeWarnText
                                anchors {
                                    left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                                    leftMargin: Tokens.s3; rightMargin: Tokens.s3
                                }
                                text: pg.modeWarn
                                color: Tokens.ink; wrapMode: Text.WordWrap
                                font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                        }
                    }
                }

                // ── CPU POWER PROFILES ──
                SettingCard {
                    width: gfxCol.colWidth
                    visible: pg.cpuTune.length > 0
                    title: I18n.tr("CPU POWER PROFILES")

                    // switch which profile is LIVE, through the shell daemon (the
                    // one owner of the pick: it banks it across reboots and keeps
                    // game mode's stash intact).
                    SettingRow {
                        visible: pg.cpuProfiles.length > 0
                        anchors.left: parent.left; anchors.right: parent.right
                        block: true
                        label: I18n.tr("Live profile")
                        desc: I18n.tr("Changes the active profile now.")
                        Seg {
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            options: pg.cpuProfiles
                            current: pg.cpuActive
                            onChose: (k) => pg.cpuSwitch(k)
                        }
                    }

                    // pick which definition to edit; this never switches the live
                    // profile, so the note below names the one that is active.
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        block: true
                        label: I18n.tr("Editing profile")
                        Seg {
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            options: pg.cpuProfiles.length ? pg.cpuProfiles : ["power-saver", "balanced", "performance"]
                            current: pg.cpuProfile
                            onChose: (k) => pg.editProfile(k)
                        }
                    }
                    Text {
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s2; bottomPadding: Tokens.s3
                        wrapMode: Text.WordWrap
                        text: pg.cpuActive !== ""
                            ? I18n.tr("This edits what the profile does, not which one is live. %1 is active now.").arg(pg.cpuActive)
                            : I18n.tr("This edits what the profile does, not which one is live.")
                        color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                    }

                    // one row per capability-gated knob for the edited profile.
                    Repeater {
                        model: pg.cpuTune
                        delegate: TuneCell {
                            required property var modelData
                            tunable: modelData
                            scope: pg.cpuProfile
                            divider: true
                        }
                    }

                    Text {
                        visible: pg.cpuError !== ""
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s1; bottomPadding: Tokens.s2
                        wrapMode: Text.WordWrap
                        text: pg.cpuError
                        color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                        font.weight: Font.Medium
                    }

                    // closing honesty: boost and PPT/TDP are firmware-governed
                    // here, so a control would report success and change nothing.
                    Text {
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s1; bottomPadding: Tokens.s3
                        wrapMode: Text.WordWrap
                        text: I18n.tr("CPU boost and PPT/TDP limits are left out on purpose. On this hardware the firmware governs them, so a slider would report success and change nothing (boost measured 95.1 vs 95.0 °C; PPT writes are accepted then ignored). See docs/power.md.")
                        color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny
                    }
                }

                // ── TUNING · THIS SESSION ──
                SettingCard {
                    width: gfxCol.colWidth
                    title: I18n.tr("TUNING · THIS SESSION")
                    visible: (pg.tune || []).length > 0

                    // the per-session promise, said plainly and kept in view.
                    Text {
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s3; bottomPadding: Tokens.s1
                        wrapMode: Text.WordWrap
                        text: I18n.tr("Tuning is live and per session. Everything resets on reboot; there is nothing to save and nothing to undo but a reboot.")
                        color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                    }

                    // presets: apply a bundle, or save the current knobs as your own.
                    Column {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: Tokens.s4; anchors.rightMargin: Tokens.s4
                        topPadding: Tokens.s2; bottomPadding: Tokens.s2
                        spacing: Tokens.s2
                        visible: (pg.tune || []).length > 0
                        Text {
                            text: I18n.tr("PRESETS")
                            color: Tokens.inkMuted; font.family: Tokens.ui
                            font.pixelSize: Tokens.fTiny; font.weight: Font.Medium
                            font.letterSpacing: Tokens.trackLabel
                        }
                        Flow {
                            width: parent.width; spacing: Tokens.s2
                            Repeater {
                                model: pg.presets
                                delegate: Row {
                                    id: prow
                                    required property var modelData
                                    spacing: 0
                                    Btn {
                                        text: prow.modelData.name
                                        onAct: pg.applyPreset(prow.modelData.name)
                                    }
                                    Btn {
                                        visible: prow.modelData.builtin !== true
                                        text: "×"; compact: true
                                        onAct: pg.deletePreset(prow.modelData.name)
                                    }
                                }
                            }
                            Btn {
                                text: I18n.tr("Save current…")
                                onAct: pg.namingPreset = true
                            }
                            Btn { text: I18n.tr("Reset all"); onAct: pg.tuneReset() }
                        }
                        // inline name entry for a new custom preset.
                        Rectangle {
                            visible: pg.namingPreset
                            width: parent.width; height: 32
                            radius: Tokens.radius; color: "transparent"
                            border.width: nameIn.activeFocus ? 2 : Tokens.border
                            border.color: nameIn.activeFocus ? Tokens.ink : Tokens.line
                            TextInput {
                                id: nameIn
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.s3; anchors.rightMargin: 90
                                verticalAlignment: Text.AlignVCenter
                                color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: 13
                                clip: true; selectByMouse: true
                                onAccepted: pg.savePreset(text)
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: nameIn.text === ""
                                    text: I18n.tr("Name this preset…")
                                    color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: 13
                                }
                            }
                            Btn {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                anchors.rightMargin: Tokens.s2
                                text: I18n.tr("Save"); primary: true; compact: true
                                onAct: pg.savePreset(nameIn.text)
                            }
                        }
                    }

                    // safe knobs, always visible; one row per probed tunable.
                    Repeater {
                        model: pg.safeTune
                        delegate: TuneCell {
                            required property var modelData
                            tunable: modelData
                            divider: true
                        }
                    }

                    // nothing writable on this hardware: say so, do not leave a void.
                    Text {
                        visible: (pg.tune || []).length === 0
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s3; bottomPadding: Tokens.s3
                        wrapMode: Text.WordWrap
                        text: I18n.tr("Your graphics driver exposes no tunable knobs on this session. Everything here is read-only on this hardware.")
                        color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                    }

                    // advanced disclosure: overclock, undervolt, clock-lock, fan.
                    Item {
                        visible: pg.advTune.length > 0
                        width: parent.width; height: visible ? 34 : 0
                        Row {
                            anchors.left: parent.left; anchors.leftMargin: Tokens.s4
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s2
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: ">"; rotation: pg.showAdvanced ? 90 : 0
                                color: advHov.hovered ? Tokens.ink : Tokens.inkMuted
                                font.family: Tokens.ui; font.pixelSize: Tokens.fMicro
                                Behavior on rotation { NumberAnimation { duration: Tokens.move; easing.type: Tokens.ease } }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: pg.showAdvanced ? I18n.tr("Hide advanced") : I18n.tr("Advanced · per session, can misbehave")
                                color: advHov.hovered ? Tokens.ink : Tokens.inkMuted
                                font.family: Tokens.ui; font.pixelSize: Tokens.fMicro
                                font.weight: Font.Medium; font.letterSpacing: Tokens.trackLabel
                            }
                        }
                        HoverHandler { id: advHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: pg.showAdvanced = !pg.showAdvanced }
                    }
                    // advanced knobs, folded behind the disclosure.
                    Column {
                        width: parent.width
                        visible: pg.showAdvanced && pg.advTune.length > 0
                        spacing: 0
                        // the warning is a bone plate and the words, never a colour.
                        Item {
                            width: parent.width
                            height: advWarnPlate.height + Tokens.s2 * 2
                            Rectangle {
                                id: advWarnPlate
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                anchors.leftMargin: Tokens.s4; anchors.rightMargin: Tokens.s4
                                height: advWarn.implicitHeight + Tokens.s3 * 2
                                radius: Tokens.radius; color: Tokens.bone
                                Text {
                                    id: advWarn
                                    anchors {
                                        left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                                        leftMargin: Tokens.s3; rightMargin: Tokens.s3
                                    }
                                    text: I18n.tr("Overclocking, undervolting and fan control can freeze the GPU or the desktop. Every change is per session and clears on reboot; if the screen misbehaves, reboot to recover.")
                                    color: Tokens.inkOnBone; wrapMode: Text.WordWrap
                                    font.family: Tokens.ui; font.pixelSize: Tokens.fSmall; font.weight: Font.Medium
                                }
                            }
                        }
                        Repeater {
                            model: pg.advTune
                            delegate: TuneCell {
                                required property var modelData
                                tunable: modelData
                                divider: true
                            }
                        }
                    }

                    Text {
                        visible: pg.tuneError !== ""
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s2; bottomPadding: Tokens.s2
                        wrapMode: Text.WordWrap
                        text: pg.tuneError
                        color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                        font.weight: Font.Medium
                    }

                    Text {
                        width: parent.width
                        leftPadding: Tokens.s4; rightPadding: Tokens.s4
                        topPadding: Tokens.s1; bottomPadding: Tokens.s3
                        wrapMode: Text.WordWrap
                        text: I18n.tr("Want deeper overclocking (voltage curves, fan curves)? Install LACT, a dedicated GPU control daemon.")
                        color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny
                    }
                }

                // ── BATTERY ──
                SettingCard {
                    width: gfxCol.colWidth
                    visible: pg.batteryTune.length > 0
                    title: I18n.tr("BATTERY")

                    Repeater {
                        model: pg.batteryTune
                        delegate: TuneCell {
                            required property var modelData
                            tunable: modelData
                            scope: "battery"
                            divider: true
                        }
                    }
                }

                // Idle timers (dim, lock, screen off) live on the Lockscreen page.

            }
        }
    }
}
