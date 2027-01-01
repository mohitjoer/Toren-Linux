pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import "../Singletons"

// Linux kernel: the version that runs, and which one starts: the standard or
// the newest. `toren kernel` does the work, in a terminal since it asks for the
// password.
Item {
    id: pg

    property var hub
    readonly property bool fullBleed: true

    property var kernels: ({})
    property bool loaded: false
    property bool asked: false

    Process {
        id: load
        command: ["toren", "kernel", "list", "--json"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try { pg.kernels = JSON.parse(this.text); } catch (e) { pg.kernels = ({}); }
                pg.loaded = true;
            }
        }
    }
    // The switch runs in a terminal, so the page looks again while one may run.
    Timer {
        interval: 5000; repeat: true
        running: pg.asked && pg.visible
        onTriggered: load.running = true
    }
    function use(name) {
        pg.asked = true;
        Spawn.run(["toren-app", "terminal", "--", "sh", "-c",
            "sudo toren kernel set " + (name === "linux-mainline" ? "linux-mainline" : "linux")
            + "; printf '\\npress enter to close '; read -r _"]);
    }

    Column {
        id: head
        anchors {
            left: parent.left; right: parent.right; top: parent.top
            leftMargin: Tokens.s6; rightMargin: Tokens.s6; topMargin: Tokens.cards ? 0 : Tokens.s6
        }
        spacing: Tokens.s3

        Text {
            text: I18n.tr("Linux kernel"); color: Tokens.ink
            font.family: Tokens.display; font.pixelSize: Tokens.fTitle; font.weight: Tokens.cards ? Font.DemiBold : Font.Normal
        }
        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("The core of the system, which runs your hardware. When you switch, the old one stays installed, so you can go back.")
            color: Tokens.inkMuted; font.family: Tokens.ui
            font.pixelSize: Tokens.fBody; wrapMode: Text.WordWrap
        }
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
        contentHeight: Math.max(col.height + Tokens.s6, height)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
        WheelScroll { }

        CardColumns {
            id: col
            width: flick.width - Tokens.s3
            spacing: Tokens.s5
            fillTo: flick.height
            minColumnWidth: 320
            maxColumns: 1

            SettingCard {
                width: col.colWidth
                title: I18n.tr("VERSION")
                collapsible: false

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    label: I18n.tr("Running now")
                    value: pg.kernels.running ? "Linux " + String(pg.kernels.running).split("_")[0] : ""
                    desc: pg.loaded && !pg.kernels.running ? I18n.tr("The kernels could not be read.") : ""
                }
                Repeater {
                    model: pg.kernels.choices || []
                    SettingRow {
                        id: row
                        required property var modelData
                        readonly property bool newest: row.modelData.name === "linux-mainline"
                        readonly property bool runs: !!row.modelData.series
                            && String(pg.kernels.running).indexOf(row.modelData.series + ".") === 0
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        label: (row.newest ? I18n.tr("Newest") : I18n.tr("Standard"))
                            + (row.modelData.series ? "  \u00b7  Linux " + row.modelData.series : "")
                        desc: row.modelData.default && !row.runs ? I18n.tr("Restart the computer to use it.")
                            : row.newest ? I18n.tr("For very new hardware. Downloads about 170 MB the first time.")
                            : I18n.tr("Gets fixes for years and changes little. Recommended.")
                        controlWidth: useBtn.width
                        Btn {
                            id: useBtn
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            text: row.modelData.default ? I18n.tr("In use") : I18n.tr("Use this one")
                            armed: !row.modelData.default
                            onAct: pg.use(row.modelData.name)
                        }
                    }
                }
            }
        }
    }
}
