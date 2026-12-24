import QtQuick
import QtQuick.Layouts
import "Singletons"
import qs.Ui.Singletons

// The recording bar, beside the chosen area: Start, then the time and Stop, with a
// switch each for the sound of the laptop and the microphone.
Rectangle {
    id: bar

    property int startedAt: 0
    property int elapsed: 0
    property string size: ""

    // false until Start is pressed
    property bool recording: false
    property bool sound: true
    property bool mic: false

    signal startRequested()
    signal stopRequested()
    signal soundToggled()
    signal micToggled()
    signal closeRequested()

    implicitWidth: row.implicitWidth + 20
    implicitHeight: 44
    radius: Theme.radius
    color: Theme.panelSolid
    border.color: Theme.hair
    border.width: 1

    Timer {
        interval: 500
        repeat: true
        triggeredOnStart: true
        running: bar.startedAt > 0
        onTriggered: bar.elapsed = Math.max(0, Math.floor(Date.now() / 1000) - bar.startedAt)
    }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 10

        Rectangle {
            implicitWidth: 10
            implicitHeight: 10
            radius: 5
            color: Theme.danger
            visible: bar.recording
            opacity: bar.startedAt > 0 && bar.elapsed % 2 === 1 ? 0.35 : 1
        }
        Text {
            visible: bar.recording
            text: Math.floor(bar.elapsed / 60) + ":" + String(bar.elapsed % 60).padStart(2, "0")
            color: Theme.ink
            font.family: Theme.mono
            font.pixelSize: 14
        }
        Text {
            text: bar.size
            color: Theme.inkDim
            font.family: Theme.mono
            font.pixelSize: 12
        }
        RowLayout {
            spacing: 4
            // a tooltip could reach into the area, so there is none while recording
            IconButton {
                icon: bar.sound ? "sound" : "soundOff"
                active: bar.sound
                tooltip: bar.recording ? "" : I18n.tr("Record desktop audio")
                Accessible.role: Accessible.Button
                Accessible.name: I18n.tr("Record desktop audio")
                onClicked: bar.soundToggled()
            }
            IconButton {
                icon: bar.mic ? "mic" : "micOff"
                active: bar.mic
                tooltip: bar.recording ? "" : I18n.tr("Record microphone")
                Accessible.role: Accessible.Button
                Accessible.name: I18n.tr("Record microphone")
                onClicked: bar.micToggled()
            }
        }
        Rectangle {
            implicitWidth: stopRow.implicitWidth + 20
            implicitHeight: 30
            radius: 6
            color: stopArea.containsMouse ? Qt.lighter(Theme.danger, 1.12) : Theme.danger
            Accessible.role: Accessible.Button
            Accessible.name: stopText.text
            RowLayout {
                id: stopRow
                anchors.centerIn: parent
                spacing: 7
                Rectangle { implicitWidth: 9; implicitHeight: 9; radius: bar.recording ? 1 : 5; color: "#ffffff" }
                Text {
                    id: stopText
                    text: bar.recording ? I18n.tr("Stop") : I18n.tr("Start")
                    color: "#ffffff"
                    font.family: Theme.ui
                    font.pixelSize: 13
                }
            }
            MouseArea {
                id: stopArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: bar.recording ? bar.stopRequested() : bar.startRequested()
            }
        }
        IconButton {
            visible: !bar.recording
            icon: "cancel"
            Accessible.role: Accessible.Button
            Accessible.name: I18n.tr("Cancel")
            onClicked: bar.closeRequested()
        }
    }
}
