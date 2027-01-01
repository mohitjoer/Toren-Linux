pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import ".."
import "../Singletons"
import "../schema/PageRows.js" as PageRows

// Default apps: which application opens links, pictures, music and so on.
// `toren default-apps` knows the kinds, what is installed for each, and writes
// the user's mimeapps.list; this page only shows and chooses.
Item {
    id: pg

    property var hub
    readonly property bool fullBleed: true

    property var kinds: []
    property bool loaded: false
    property string error: ""
    // the kind whose list is open, or null
    property var picking: null

    function appName(kind) {
        for (var i = 0; i < kind.apps.length; i++)
            if (kind.apps[i].id === kind.current)
                return kind.apps[i].name;
        return I18n.tr("Nothing installed");
    }
    // Two apps can share a name ("Files"): their ids tell them apart.
    function labelsFor(kind) {
        var seen = {}, out = {};
        kind.apps.forEach(function (a) { seen[a.name] = (seen[a.name] || 0) + 1; });
        kind.apps.forEach(function (a) { out[a.id] = seen[a.name] > 1 ? a.name + " (" + a.id + ")" : a.name; });
        return out;
    }
    function run(args) {
        if (apply.running)
            return;
        pg.error = "";
        apply.command = ["toren", "default-apps"].concat(args);
        apply.running = true;
    }

    Process {
        id: list
        running: true
        command: ["toren", "default-apps", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { pg.kinds = JSON.parse(text); }
                catch (e) { pg.error = I18n.tr("The list of apps could not be read."); }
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
            text: I18n.tr("Default apps"); color: Tokens.ink
            font.family: Tokens.display; font.pixelSize: Tokens.fTitle; font.weight: Tokens.cards ? Font.DemiBold : Font.Normal
        }
        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("What opens when you click a link or double-click a file. Kinds you have not changed follow the apps Toren comes with.")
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
                title: I18n.tr("OPENS WITH")
                collapsible: false

                Repeater {
                    model: pg.kinds
                    SettingRow {
                        id: kindRow
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        label: modelData.label
                        desc: modelData.apps.length === 0 ? I18n.tr("Install one from the Store and it shows up here.") : ""
                        value: pg.appName(modelData)
                        controlWidth: actions.width

                        Row {
                            id: actions
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s2
                            Btn {
                                visible: kindRow.modelData.chosen
                                compact: true
                                text: I18n.tr("RESET")
                                armed: !apply.running
                                onAct: pg.run(["reset", kindRow.modelData.kind])
                            }
                            Btn {
                                compact: true
                                text: I18n.tr("CHANGE")
                                armed: !apply.running && kindRow.modelData.apps.some(a => a.id !== kindRow.modelData.current)
                                onAct: { pg.picking = kindRow.modelData; picker.open(); }
                            }
                        }
                    }
                }
            }

            DesktopCard {
                width: col.colWidth
                hub: pg.hub
                title: I18n.tr("TERMINAL")
                collapsible: false
                rows: PageRows.defaultApps
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        visible: pg.picking !== null
        onClicked: pg.picking = null
        onWheel: wheel => wheel.accepted = true
        Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.5) }
        Picker {
            id: picker
            anchors.centerIn: parent
            title: pg.picking ? pg.picking.label : ""
            options: pg.picking ? pg.picking.apps.map(a => a.id) : []
            labels: pg.picking ? pg.labelsFor(pg.picking) : ({})
            current: pg.picking ? pg.picking.current : ""
            onChose: id => { pg.run(["set", pg.picking.kind, id]); pg.picking = null; }
            onDismissed: pg.picking = null
            MouseArea { anchors.fill: parent; z: -1 }
        }
    }
}
