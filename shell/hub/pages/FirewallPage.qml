pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import ".."

// What the inbound firewall lets in: one switch per known service, and ports of
// the person's own. Read from `toren firewall --json`; changed by the same
// command through pkexec, which asks for the password.
Item {
    id: pg

    property var hub

    property bool loaded: false
    property bool on: true
    property var services: []
    property var ports: []
    property string proto: "both"
    property bool anywhere: false

    function refresh() { status.running = true; }
    Component.onCompleted: refresh()

    function portId(p) { return p.ports + (p.proto === "both" ? "" : "/" + p.proto); }
    readonly property bool portOk: /^\d{1,5}(-\d{1,5})?$/.test(portField.text.trim())
    function openPort() {
        if (!pg.portOk) return;
        var cmd = ["pkexec", "toren", "firewall", "allow", portField.text.trim() + (pg.proto === "both" ? "" : "/" + pg.proto)];
        if (nameField.text.trim() !== "") cmd.push("--name", nameField.text.trim());
        if (pg.anywhere) cmd.push("--anywhere");
        task.run(cmd, "", "open");
    }

    Process {
        id: status
        command: ["toren", "firewall", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var v = JSON.parse(text);
                    pg.on = v.on; pg.services = v.services; pg.ports = v.ports; pg.loaded = true;
                } catch (e) { pg.loaded = false; }
            }
        }
    }
    AdminTask {
        id: task
        onDone: (ok, out, was) => {
            if (ok && was === "open") { portField.text = ""; nameField.text = ""; pg.anywhere = false; pg.proto = "both"; }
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
            text: I18n.tr("Firewall"); color: Tokens.ink
            font.family: Tokens.display; font.pixelSize: Tokens.fTitle; font.weight: Tokens.cards ? Font.DemiBold : Font.Normal
        }
        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("Other computers cannot connect to this one unless you allow it here. Browsing, updates and everything else you start yourself always works.")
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
                visible: pg.loaded && !pg.on
                collapsible: false
                title: I18n.tr("THE FIREWALL IS OFF")
                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    label: I18n.tr("Nothing is being blocked")
                    desc: I18n.tr("The nftables service is not switched on, so what you choose below has no effect until it is.")
                    controlWidth: Tokens.px(110)
                    Btn {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.tr("Turn on"); primary: true; armed: !task.busy
                        onAct: task.run(["pkexec", "ln", "-sfn", "/etc/sv/nftables", "/var/service/nftables"])
                    }
                }
            }

            SettingCard {
                width: col.width
                title: I18n.tr("ALLOW IN")
                summary: pg.services.filter(function (s) { return s.on; }).length + " " + I18n.tr("ALLOWED")

                Repeater {
                    model: pg.services
                    SettingRow {
                        id: srow
                        required property var modelData
                        required property int index
                        anchors.left: parent ? parent.left : undefined
                        anchors.right: parent ? parent.right : undefined
                        divider: index > 0
                        label: srow.modelData.name
                        desc: srow.modelData.about
                        controlWidth: Tokens.px(60)
                        Sw {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            on: srow.modelData.on === true
                            enabled: !task.busy
                            opacity: task.busy && task.tag === srow.modelData.id ? 0.5 : 1
                            onToggled: (v) => task.run(["pkexec", "toren", "firewall", v ? "allow" : "block", srow.modelData.id], "", srow.modelData.id)
                        }
                    }
                }
                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    visible: !pg.loaded && !status.running
                    label: I18n.tr("The firewall could not be read")
                    desc: I18n.tr("Update Toren, then open this page again.")
                }
            }

            SettingCard {
                width: col.width
                title: I18n.tr("OTHER PORTS")
                summary: pg.ports.length + " " + I18n.tr("OPEN")

                Repeater {
                    model: pg.ports
                    SettingRow {
                        id: prow
                        required property var modelData
                        required property int index
                        anchors.left: parent ? parent.left : undefined
                        anchors.right: parent ? parent.right : undefined
                        divider: index > 0
                        label: prow.modelData.name !== "" ? prow.modelData.name : I18n.tr("Port %1").arg(prow.modelData.ports)
                        desc: I18n.tr("Port %1").arg(prow.modelData.ports)
                            + (prow.modelData.proto === "both" ? "" : " · " + prow.modelData.proto.toUpperCase())
                            + " · " + (prow.modelData.anywhere ? I18n.tr("open to the internet too") : I18n.tr("your local network only"))
                        controlWidth: Tokens.px(110)
                        Btn {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: I18n.tr("Close"); armed: !task.busy
                            onAct: task.run(["pkexec", "toren", "firewall", "block", pg.portId(prow.modelData)])
                        }
                    }
                }
                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    divider: pg.ports.length > 0
                    label: I18n.tr("Open a port")
                    desc: I18n.tr("For a game server or an app not listed above. One port, or a range like 8000-8010.")
                    block: true
                    Flow {
                        id: portFlow
                        readonly property real beside: width - portField.width - protoSeg.width - openBtn.width - Tokens.s2 * 3
                        anchors.left: parent.left; anchors.right: parent.right
                        spacing: Tokens.s2
                        Field { id: portField; width: Tokens.px(110); placeholder: I18n.tr("Port"); tabular: true; onAccepted: pg.openPort() }
                        Field { id: nameField; width: portFlow.beside >= Tokens.px(120) ? portFlow.beside : portFlow.width - portField.width - Tokens.s2; placeholder: I18n.tr("What it is for"); onAccepted: pg.openPort() }
                        Seg {
                            id: protoSeg
                            options: ["both", "tcp", "udp"]
                            current: pg.proto
                            onChose: (k) => pg.proto = k
                        }
                        Btn { id: openBtn; text: I18n.tr("Open"); primary: true; armed: pg.portOk && !task.busy; onAct: pg.openPort() }
                    }
                }
                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    label: I18n.tr("Open it to the internet too")
                    desc: I18n.tr("Off: only devices on your own network can connect. Friends elsewhere also need your router to forward the port.")
                    controlWidth: Tokens.px(60)
                    Sw {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        on: pg.anywhere
                        onToggled: (v) => pg.anywhere = v
                    }
                }
            }
        }
    }
}
