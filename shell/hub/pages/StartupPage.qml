pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import ".."
import "../Singletons"

// Startup apps: what starts by itself after login. `toren-hubd autostart` keeps
// the list and writes it into the compositor's start hook.
Item {
    id: pg

    property var hub
    readonly property bool fullBleed: true

    property var entries: []
    property bool loaded: false
    property bool picking: false
    property string error: ""

    // The app a command belongs to, so the list reads as names.
    readonly property var names: {
        var out = {};
        var src = (typeof DesktopEntries !== "undefined" && DesktopEntries.applications)
            ? DesktopEntries.applications.values : [];
        for (var i = 0; i < src.length; i++)
            if (src[i] && !src[i].noDisplay && src[i].command)
                out[src[i].command.join(" ").trim()] = src[i].name;
        return out;
    }
    function run(args) {
        if (apply.running)
            return;
        pg.error = "";
        apply.command = ["toren-hubd", "autostart"].concat(args);
        apply.running = true;
    }
    function add(command) {
        command = command.trim();
        if (!command.length)
            return;
        if (pg.entries.some(e => e.command === command)) {
            pg.error = I18n.tr("That is already in the list.");
            return;
        }
        pg.run(["add", command]);
        custom.clear();
    }

    Process {
        id: list
        running: true
        command: ["toren-hubd", "autostart", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { pg.entries = JSON.parse(text) || []; }
                catch (e) { pg.error = I18n.tr("The list of startup apps could not be read."); }
                pg.loaded = true;
            }
        }
    }
    Process {
        id: apply
        stderr: StdioCollector { id: applyErr }
        onExited: code => {
            if (code !== 0)
                pg.error = applyErr.text.trim() || I18n.tr("The change could not be saved.");
            list.running = true;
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
            text: I18n.tr("Startup apps"); color: Tokens.ink
            font.family: Tokens.display; font.pixelSize: Tokens.fTitle; font.weight: Tokens.cards ? Font.DemiBold : Font.Normal
        }
        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("Apps that start by themselves when you log in. Changes take effect at the next login; nothing is started or closed now.")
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
                title: I18n.tr("STARTS AT LOGIN")
                collapsible: false

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    visible: pg.loaded && pg.entries.length === 0
                    height: visible ? implicitHeight : 0
                    label: "No startup apps yet"
                    desc: "The desktop itself always starts; it is not listed here."
                }
                Repeater {
                    model: pg.entries
                    SettingRow {
                        id: entry
                        required property var modelData
                        required property int index
                        readonly property string command: String(modelData.command || "")
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        label: pg.names[command] || command
                        desc: pg.names[command] ? command : ""
                        controlWidth: removeBtn.width
                        Btn {
                            id: removeBtn
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            text: I18n.tr("REMOVE")
                            armed: !apply.running
                            onAct: pg.run(["remove", String(entry.index)])
                        }
                    }
                }
            }

            SettingCard {
                width: col.colWidth
                title: I18n.tr("ADD")
                collapsible: false

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    label: "An app"
                    desc: "Choose from the apps on this computer."
                    controlWidth: chooseBtn.width
                    Btn {
                        id: chooseBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: I18n.tr("CHOOSE")
                        armed: !apply.running
                        onAct: pg.picking = true
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    label: "A command"
                    desc: "For a script, or an app with options of its own."
                    footH: 30
                    Row {
                        anchors.fill: parent
                        spacing: Tokens.s2
                        Field {
                            id: custom
                            width: parent.width - addBtn.width - Tokens.s2
                            tabular: true
                            placeholder: "nm-applet --indicator"
                            onAccepted: pg.add(custom.text)
                        }
                        Btn {
                            id: addBtn
                            height: custom.height
                            text: I18n.tr("ADD")
                            armed: !apply.running && custom.text.trim().length > 0
                            onAct: pg.add(custom.text)
                        }
                    }
                }
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: pg.picking
        sourceComponent: AppPicker {
            title: I18n.tr("Start at login")
            onChosen: cmd => { pg.add(cmd); pg.picking = false; }
            onDismissed: pg.picking = false
        }
    }
}
