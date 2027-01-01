pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import ".."
import "../Singletons"

// Storage: how full each disk is, what takes the space, and freeing some of it.
// `toren storage` measures; anything that needs a password or asks a question
// of its own runs in a terminal.
Item {
    id: pg

    property var hub
    readonly property bool fullBleed: true

    property var disks: []
    property var items: []
    property var health: []
    property int snapshots: 0
    property bool loaded: false
    property string error: ""
    property bool confirmTrash: false

    readonly property real largest: items.reduce((m, i) => Math.max(m, i.bytes), 1)
    readonly property var sick: health.filter(h => h.status === "warn" || h.status === "fail")
    // Folders that are the user's own, so opening them makes sense.
    readonly property var openable: ["download", "documents", "pictures", "videos", "music", "home"]

    function size(bytes) {
        var units = ["B", "kB", "MB", "GB", "TB"], i = 0;
        while (bytes >= 1000 && i < units.length - 1) { bytes /= 1000; i++; }
        return (bytes >= 10 || i === 0 ? Math.round(bytes) : bytes.toFixed(1)) + " " + units[i];
    }
    function bytesOf(key) {
        for (var i = 0; i < items.length; i++)
            if (items[i].key === key)
                return items[i].bytes;
        return 0;
    }
    function diskName(d) {
        return d.mount === "/" ? I18n.tr("This computer") : d.mount.split("/").pop();
    }
    function inTerminal(script) {
        Spawn.run(["toren-app", "terminal", "--", "sh", "-c",
            script + "; printf '\\npress enter to close '; read -r _"]);
    }

    Process {
        id: measure
        running: true
        command: ["toren", "storage", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var r = JSON.parse(text);
                    pg.disks = r.disks; pg.items = r.items; pg.health = r.health; pg.snapshots = r.snapshots;
                    pg.loaded = true;
                } catch (e) {
                    pg.error = I18n.tr("The disk could not be measured.");
                }
            }
        }
    }
    Process {
        id: empty
        command: ["toren", "storage", "clean", "trash"]
        stderr: StdioCollector { id: emptyErr }
        onExited: code => {
            pg.error = code !== 0 ? (emptyErr.text.trim() || I18n.tr("The trash could not be emptied.")) : "";
            measure.running = true;
        }
    }
    Timer { id: confirmTimer; interval: 5000; onTriggered: pg.confirmTrash = false }

    Column {
        id: head
        anchors {
            left: parent.left; right: parent.right; top: parent.top
            leftMargin: Tokens.s6; rightMargin: Tokens.s6; topMargin: Tokens.cards ? 0 : Tokens.s6
        }
        spacing: Tokens.s3

        Text {
            text: I18n.tr("Storage"); color: Tokens.ink
            font.family: Tokens.display; font.pixelSize: Tokens.fTitle; font.weight: Tokens.cards ? Font.DemiBold : Font.Normal
        }
        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("What takes the space on your disks, and ways to get some back.")
            color: Tokens.inkMuted; font.family: Tokens.ui
            font.pixelSize: Tokens.fBody; wrapMode: Text.WordWrap
        }
        Text {
            visible: pg.error.length > 0
            width: Math.min(parent.width, 720)
            text: pg.error
            color: Tokens.ink; font.family: Tokens.ui
            font.pixelSize: Tokens.fSmall; wrapMode: Text.WordWrap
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
                title: I18n.tr("DISKS")
                collapsible: false

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    visible: !pg.loaded && pg.error.length === 0
                    height: visible ? implicitHeight : 0
                    label: "Measuring…"
                }
                Repeater {
                    model: pg.disks
                    SettingRow {
                        id: disk
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        label: pg.diskName(modelData)
                        desc: I18n.tr("%1 free of %2").arg(pg.size(modelData.free)).arg(pg.size(modelData.total))
                        footH: 8
                        Rectangle {
                            anchors.fill: parent
                            color: Tokens.tint10
                            Rectangle {
                                width: parent.width * Math.min(1, disk.modelData.used / disk.modelData.total)
                                height: parent.height
                                color: Tokens.sun
                            }
                        }
                    }
                }
                Repeater {
                    model: pg.sick
                    SettingRow {
                        required property var modelData
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        label: modelData.status === "fail" ? I18n.tr("%1 is failing").arg(modelData.model) : I18n.tr("%1 may be wearing out").arg(modelData.model)
                        desc: modelData.detail + " " + I18n.tr("Copy your important files to another disk.")
                    }
                }
            }

            SettingCard {
                width: col.colWidth
                title: I18n.tr("WHAT TAKES THE SPACE")
                collapsible: false

                Repeater {
                    model: pg.items.filter(i => i.bytes > 0)
                    SettingRow {
                        id: item
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        label: modelData.label
                        value: pg.size(modelData.bytes)
                        readonly property bool roomy: width > 480
                        controlWidth: roomy ? 230 : 60
                        Item {
                            anchors.fill: parent
                            Rectangle {
                                visible: item.roomy
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: 160; height: 6
                                color: Tokens.tint10
                                Rectangle {
                                    width: Math.max(2, parent.width * item.modelData.bytes / pg.largest)
                                    height: parent.height
                                    color: Tokens.sun
                                }
                            }
                            Btn {
                                visible: pg.openable.indexOf(item.modelData.key) >= 0
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                compact: true
                                text: I18n.tr("OPEN")
                                onAct: Quickshell.execDetached(["xdg-open", item.modelData.path])
                            }
                        }
                    }
                }
            }

            SettingCard {
                width: col.colWidth
                title: I18n.tr("FREE UP SPACE")
                collapsible: false

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    label: "Trash"
                    desc: pg.confirmTrash ? "This cannot be undone." : "Files you deleted, kept until you empty it."
                    value: pg.loaded ? pg.size(pg.bytesOf("trash")) : ""
                    controlWidth: trashBtn.width
                    Btn {
                        id: trashBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        primary: pg.confirmTrash
                        text: pg.confirmTrash ? I18n.tr("DELETE FOR GOOD") : I18n.tr("EMPTY")
                        armed: pg.bytesOf("trash") > 0 && !empty.running && !measure.running
                        onAct: {
                            if (pg.confirmTrash) {
                                confirmTimer.stop();
                                pg.confirmTrash = false;
                                empty.running = true;
                            } else {
                                pg.confirmTrash = true;
                                confirmTimer.restart();
                            }
                        }
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    label: "Downloaded packages"
                    desc: "Old installers and packages nothing needs. Opens a terminal that asks first."
                    value: pg.loaded ? pg.size(pg.bytesOf("packages")) : ""
                    controlWidth: pkgBtn.width
                    Btn {
                        id: pkgBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: I18n.tr("CLEAN UP")
                        onAct: pg.inTerminal("toren clean")
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    label: "Unused Flatpak parts"
                    desc: "Shared parts no app uses any more. Opens a terminal that asks first."
                    controlWidth: flatpakBtn.width
                    Btn {
                        id: flatpakBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: I18n.tr("CLEAN UP")
                        onAct: pg.inTerminal("toren storage clean apps")
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    visible: pg.snapshots > 0
                    height: visible ? implicitHeight : 0
                    divider: true
                    label: "System snapshots"
                    desc: "Older versions of the system you can go back to. Old automatic ones are removed by themselves."
                    value: String(pg.snapshots)
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    label: "Measure again"
                    controlWidth: againBtn.width
                    Btn {
                        id: againBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: measure.running ? I18n.tr("MEASURING") : I18n.tr("REFRESH")
                        armed: !measure.running
                        onAct: measure.running = true
                    }
                }
            }
        }
    }
}
