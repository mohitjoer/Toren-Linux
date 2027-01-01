pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import ".."

// Printers, over `toren printer`: the ones set up, with what each is doing, and
// finding and adding another. Reading, the default and a test page need no
// password; the rest go through pkexec.
Item {
    id: pg

    property var hub

    property bool loaded: false
    property var state_: ({ service: true, discovery: false, drivers: false, printers: [] })
    property var found: null        // null until a search has run
    property string removing: ""    // the printer whose removal is being confirmed
    property var choosing: null     // the found printer a driver is being chosen for
    property var models: []

    function refresh() { status.running = true; }
    Component.onCompleted: refresh()
    // a printer's state changes by itself: paper runs out, a page finishes
    Timer { interval: 4000; repeat: true; running: pg.visible && pg.state_.printers.length > 0; onTriggered: pg.refresh() }

    function search() { task.run(["pkexec", "toren", "printer", "scan", "--json"], "", "scan"); }
    function add(p, model) {
        var cmd = ["pkexec", "toren", "printer", "add", p.address, "--name", p.name];
        if (model) cmd.push("--model", model);
        task.run(cmd, "", "add");
    }
    function pick(p) {
        if (p.driverless) { pg.add(p); return; }
        pg.choosing = p;
        modelList.command = ["toren", "printer", "models", p.name];
        modelList.running = true;
    }
    function addAddress() {
        var a = addressField.text.trim();
        if (a !== "") pg.add({ address: a, name: a.replace(/^[a-z]+:\/\//, "").split(/[/:]/)[0] });
    }

    Process {
        id: status
        command: ["toren", "printer", "--json"]
        stdout: StdioCollector {
            // read every few seconds: only a change may rebuild the rows
            property string before: ""
            onStreamFinished: {
                if (text === before) return;
                before = text;
                try { pg.state_ = JSON.parse(text); pg.loaded = true; } catch (e) { pg.loaded = false; }
            }
        }
    }
    Process {
        id: modelList
        stdout: StdioCollector {
            onStreamFinished: {
                try { pg.models = JSON.parse(text); } catch (e) { pg.models = []; }
                if (pg.models.length > 0) { modelPick.visible = true; mp.open(); }
                else task.error = pg.state_.drivers
                    ? I18n.tr("No driver here fits %1. Its maker may have one for Linux.").arg(pg.choosing.name)
                    : I18n.tr("%1 needs a driver. Install the extra drivers below, then add it again.").arg(pg.choosing.name);
            }
        }
    }
    AdminTask {
        id: task
        onDone: (ok, out, was) => {
            if (ok && was === "scan") { try { pg.found = JSON.parse(out); } catch (e) { pg.found = []; } }
            if (ok && was === "add") { pg.found = null; addressField.text = ""; task.note = I18n.tr("The printer is ready. Print a test page to check it."); }
            if (ok && was === "test") task.note = I18n.tr("A test page is on its way.");
            if (ok && was === "discovery") task.note = pg.state_.discovery ? "" : I18n.tr("Give it a few seconds, then search.");
            pg.removing = "";
            pg.refresh();
        }
    }

    Column {
        id: head
        anchors {
            left: parent.left; right: parent.right; top: parent.top
            leftMargin: Tokens.s6; rightMargin: Tokens.s6; topMargin: Tokens.cards ? 0 : Tokens.s6
        }
        spacing: Tokens.s3
        Text {
            text: I18n.tr("Printers"); color: Tokens.ink
            font.family: Tokens.display; font.pixelSize: Tokens.fTitle; font.weight: Tokens.cards ? Font.DemiBold : Font.Normal
        }
        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("Add a printer by USB or over your network. Most made since 2015 work without a driver.")
            color: Tokens.inkMuted; font.family: Tokens.ui
            font.pixelSize: Tokens.fBody; wrapMode: Text.WordWrap
        }
        TaskNote { width: Math.min(parent.width, 720); task: task }
    }

    Flickable {
        id: flick
        anchors {
            left: parent.left; right: parent.right
            top: head.bottom; bottom: parent.bottom
            leftMargin: Tokens.s6; rightMargin: Tokens.s6
            topMargin: Tokens.s5; bottomMargin: Tokens.s6
        }
        contentWidth: width
        contentHeight: col.height + Tokens.s5
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
        WheelScroll { }

        Column {
            id: col
            width: Math.min(flick.width - Tokens.s3, Tokens.px(860))
            spacing: Tokens.s5

            SettingCard {
                width: col.width
                title: I18n.tr("YOUR PRINTERS")
                summary: "" + pg.state_.printers.length

                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    visible: pg.loaded && !pg.state_.service
                    label: I18n.tr("Printing is off")
                    desc: I18n.tr("Turn it on to add and use printers.")
                    controlWidth: Tokens.px(110)
                    Btn {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.tr("Turn on"); primary: true; armed: !task.busy
                        onAct: { task.run(["pkexec", "toren", "enable", "printing"]); later.restart(); }
                    }
                    // the service answers a few seconds after it is linked
                    Timer { id: later; interval: 8000; onTriggered: pg.refresh() }
                }
                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    visible: pg.state_.service && pg.state_.printers.length === 0
                    label: I18n.tr("No printers yet")
                    desc: I18n.tr("Search for one below, or type its address.")
                }
                Repeater {
                    model: pg.state_.printers
                    SettingRow {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool asking: pg.removing === row.modelData.name
                        anchors.left: parent ? parent.left : undefined
                        anchors.right: parent ? parent.right : undefined
                        divider: index > 0
                        label: row.modelData.label
                        desc: {
                            var m = row.modelData, s = [];
                            if (row.asking) return I18n.tr("Remove this printer? You can add it again later.");
                            if (m.default) s.push(I18n.tr("Default"));
                            s.push(m.state === "stopped" ? I18n.tr("Stopped") + (m.detail !== "" ? ": " + m.detail : "")
                                : m.state === "printing" ? I18n.tr("Printing") : I18n.tr("Ready"));
                            if (m.jobs > 0) s.push(m.jobs === 1 ? I18n.tr("1 document waiting") : I18n.tr("%1 documents waiting").arg(m.jobs));
                            return s.join(" · ");
                        }
                        controlWidth: btns.width
                        Row {
                            id: btns
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s2
                            Btn { visible: !row.asking && row.modelData.state === "stopped"; text: I18n.tr("Resume"); primary: true; armed: !task.busy; onAct: task.run(["pkexec", "toren", "printer", "resume", row.modelData.name]) }
                            Btn { visible: !row.asking && row.modelData.jobs > 0; text: I18n.tr("Cancel printing"); armed: !task.busy; onAct: task.run(["toren", "printer", "cancel", row.modelData.name]) }
                            Btn { visible: !row.asking && !row.modelData.default; text: I18n.tr("Make default"); armed: !task.busy; onAct: task.run(["toren", "printer", "default", row.modelData.name]) }
                            Btn { visible: !row.asking && row.modelData.jobs === 0 && row.modelData.state === "ready"; text: I18n.tr("Test page"); armed: !task.busy; onAct: task.run(["toren", "printer", "test", row.modelData.name], "", "test") }
                            Btn { visible: !row.asking; text: I18n.tr("Remove"); armed: !task.busy; onAct: pg.removing = row.modelData.name }
                            Btn { visible: row.asking; text: I18n.tr("Remove"); primary: true; armed: !task.busy; onAct: task.run(["pkexec", "toren", "printer", "remove", row.modelData.name]) }
                            Btn { visible: row.asking; text: I18n.tr("Keep it"); onAct: pg.removing = "" }
                        }
                    }
                }
            }

            SettingCard {
                width: col.width
                visible: pg.state_.service
                title: I18n.tr("ADD A PRINTER")

                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    label: I18n.tr("Find printers on your network")
                    desc: I18n.tr("Also finds newer USB printers. While it is on, this computer's name can be seen on your network.")
                    controlWidth: Tokens.px(60)
                    Sw {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        on: pg.state_.discovery === true
                        enabled: !task.busy
                        opacity: task.busy && task.tag === "discovery" ? 0.5 : 1
                        onToggled: (v) => task.run(["pkexec", "toren", "printer", "discovery", v ? "on" : "off"], "", "discovery")
                    }
                }
                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    divider: true
                    label: I18n.tr("Search for printers")
                    desc: task.busy && task.tag === "scan" ? I18n.tr("Searching. This takes about ten seconds.")
                        : pg.found === null ? I18n.tr("Switch the printer on first, and plug it in if it uses USB.")
                        : pg.found.length === 0 ? (pg.state_.discovery ? I18n.tr("Nothing new was found. Check that the printer is on and on the same network.")
                                                                       : I18n.tr("Nothing was found by USB. For a network printer, turn on the switch above."))
                        : I18n.tr("Pick yours below.")
                    controlWidth: Tokens.px(120)
                    Btn {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: task.busy && task.tag === "scan" ? I18n.tr("Searching") : I18n.tr("Search")
                        primary: true; armed: !task.busy
                        onAct: pg.search()
                    }
                }
                Repeater {
                    model: pg.found || []
                    SettingRow {
                        id: frow
                        required property var modelData
                        anchors.left: parent ? parent.left : undefined
                        anchors.right: parent ? parent.right : undefined
                        divider: true
                        label: frow.modelData.name
                        desc: frow.modelData.driverless ? I18n.tr("Ready to use, no driver needed") : I18n.tr("Older printer: you choose its model next")
                        controlWidth: Tokens.px(110)
                        Btn {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: I18n.tr("Add"); armed: !task.busy
                            onAct: pg.pick(frow.modelData)
                        }
                    }
                }
                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    divider: true
                    label: I18n.tr("Add by address")
                    desc: I18n.tr("The printer's IP address, from its own screen or your router.")
                    footH: 30
                    Row {
                        anchors.fill: parent
                        spacing: Tokens.s2
                        Field { id: addressField; width: Math.min(Tokens.px(320), parent.width - addBtn.width - Tokens.s2); placeholder: "192.168.1.50"; tabular: true; onAccepted: pg.addAddress() }
                        Btn { id: addBtn; anchors.verticalCenter: parent.verticalCenter; text: task.busy && task.tag === "add" ? I18n.tr("Adding") : I18n.tr("Add"); armed: addressField.text.trim() !== "" && !task.busy; onAct: pg.addAddress() }
                    }
                }
                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    divider: true
                    label: I18n.tr("Drivers for older printers")
                    desc: pg.state_.drivers ? I18n.tr("Installed") : I18n.tr("For HP, Epson, Canon, Brother and Samsung printers that need one. About 210 MB.")
                    controlWidth: Tokens.px(120)
                    Btn {
                        visible: !pg.state_.drivers
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: task.busy && task.tag === "drivers" ? I18n.tr("Installing") : I18n.tr("Install"); armed: !task.busy
                        onAct: task.run(["pkexec", "toren", "printer", "drivers"], "", "drivers")
                    }
                }
            }
        }
    }

    Item {
        id: modelPick
        anchors.fill: parent
        visible: false
        z: 50
        Rectangle {
            anchors.fill: parent
            color: Tokens.paper
            opacity: 0.55
            TapHandler { onTapped: modelPick.visible = false }
        }
        Picker {
            id: mp
            anchors.centerIn: parent
            title: I18n.tr("Choose the model")
            options: pg.models.map(function (m) { return m.id; })
            labels: { var l = {}; for (var i = 0; i < pg.models.length; i++) l[pg.models[i].id] = pg.models[i].name; return l; }
            onChose: (k) => { modelPick.visible = false; pg.add(pg.choosing, k); }
            onDismissed: modelPick.visible = false
        }
    }
}
