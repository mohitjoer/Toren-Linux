import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// While the screen is recorded: a red timer, and a click stops it. In a bar
// that stands on a side there is room for the dot alone.
Rectangle {
    id: recordMark
    property bool vertical: false
    property int startedAt: 0
    property int elapsed: 0
    visible: startedAt > 0
    implicitWidth: vertical ? 24 : recordRow.implicitWidth + 16
    implicitHeight: 24
    radius: Appearance.corner(4)
    color: recordMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
    Accessible.role: Accessible.Button
    Accessible.name: Translation.tr("Stop recording")

    function tick() { elapsed = Math.max(0, Math.floor(Date.now() / 1000) - startedAt); }

    FileView {
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/toren-recording"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { recordMark.startedAt = parseInt(text()) || 0; recordMark.tick(); }
        onLoadFailed: recordMark.startedAt = 0
    }
    Timer {
        interval: 1000
        repeat: true
        running: recordMark.visible
        onTriggered: recordMark.tick()
    }
    RowLayout {
        id: recordRow
        anchors.centerIn: parent
        spacing: 6
        Rectangle {
            implicitWidth: 9
            implicitHeight: 9
            radius: width / 2
            color: "#e2342a"
        }
        StyledText {
            visible: !recordMark.vertical
            text: Math.floor(recordMark.elapsed / 60) + ":" + String(recordMark.elapsed % 60).padStart(2, "0")
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colOnLayer1
        }
    }
    MouseArea {
        id: recordMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: Quickshell.execDetached([Directories.recordScriptPath])
    }
    StyledToolTip {
        extraVisibleCondition: recordMouse.containsMouse
        text: Translation.tr("Stop recording")
    }
}
