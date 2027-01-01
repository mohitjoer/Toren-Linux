pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons

// AI control: whether an AI tool may use `toren-agent desktop`, what that
// allows, and what was done with it. `toren-agent` owns the setting and the log.
Item {
    id: pg

    property var hub

    property bool on: false
    property bool known: false  // toren-agent answered
    property var log: []        // toren-agent desktop log --json, oldest first
    readonly property var recent: pg.log.slice(-8).reverse()

    property string failure: ""   // why the last change was refused
    function refresh() { status.running = true; history.running = true; }
    Component.onCompleted: refresh()

    Process {
        id: status
        command: ["toren-agent", "desktop", "status", "--json"]
        stdout: StdioCollector { onStreamFinished: { try { pg.on = JSON.parse(text).enabled === true; pg.known = true; } catch (e) { pg.known = false; } } }
    }
    Process {
        id: history
        command: ["toren-agent", "desktop", "log", "--json"]
        stdout: StdioCollector { onStreamFinished: { try { pg.log = JSON.parse(text) || []; } catch (e) { pg.log = []; } } }
    }
    Process {
        id: change
        stderr: StdioCollector { id: changeErr }
        onExited: code => {
            pg.failure = code === 0 ? "" : changeErr.text.trim().split("\n").pop() || I18n.tr("That did not work.");
            status.running = true;
        }
    }
    Timer { interval: 3000; repeat: true; running: pg.visible && pg.on; onTriggered: history.running = true }

    Column {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: Tokens.s3
        Text {
            text: I18n.tr("AI control"); color: Tokens.ink
            font.family: Tokens.display; font.pixelSize: Tokens.fTitle; font.weight: Tokens.cards ? Font.DemiBold : Font.Normal
        }
        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("Let your AI tools do simple things on this desktop when you ask them to, such as opening an app or changing the volume.")
            color: Tokens.inkMuted; font.family: Tokens.ui
            font.pixelSize: Tokens.fBody; wrapMode: Text.WordWrap
        }
    }

    Flickable {
        id: flick
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: Tokens.s5 }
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
                title: I18n.tr("PERMISSION")
                summary: pg.on ? I18n.tr("ON") : I18n.tr("OFF")

                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    label: I18n.tr("Let AI tools control the desktop")
                    refused: pg.failure !== ""
                    desc: pg.failure !== "" ? pg.failure : pg.known ? I18n.tr("A notification shows each thing they do. Turn this off to stop them at once.")
                                   : I18n.tr("toren-agent did not answer; is Toren up to date?")
                    controlWidth: Tokens.px(70)
                    Sw {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        on: pg.on
                        enabled: pg.known && !change.running
                        onToggled: (v) => {
                            change.command = ["toren-agent", "desktop", v ? "enable" : "disable"];
                            change.running = true;
                        }
                    }
                }
            }

            SettingCard {
                width: col.width
                title: I18n.tr("WHAT THEY CAN DO")
                Repeater {
                    model: [
                        { label: I18n.tr("Open apps"), desc: I18n.tr("Any app you have installed, but not files or web addresses.") },
                        { label: I18n.tr("Manage windows"), desc: I18n.tr("See their titles, switch to them, move them between workspaces, float them or make them fullscreen.") },
                        { label: I18n.tr("Close windows"), desc: I18n.tr("Only after you allow it in a notification, each time.") },
                        { label: I18n.tr("Sound, brightness and look"), desc: I18n.tr("Volume, screen brightness, theme and window layout.") }
                    ]
                    SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent ? parent.left : undefined
                        anchors.right: parent ? parent.right : undefined
                        divider: index > 0
                        label: modelData.label
                        desc: modelData.desc
                    }
                }
            }

            SettingCard {
                width: col.width
                title: I18n.tr("RECENT ACTIONS")
                Repeater {
                    model: pg.recent
                    SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent ? parent.left : undefined
                        anchors.right: parent ? parent.right : undefined
                        divider: index > 0
                        label: modelData.action
                        desc: new Date(modelData.time * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat)
                    }
                }
                SettingRow {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    visible: pg.recent.length === 0
                    label: I18n.tr("Nothing yet")
                    desc: I18n.tr("What AI tools do on your desktop is listed here.")
                }
            }
        }
    }
}
