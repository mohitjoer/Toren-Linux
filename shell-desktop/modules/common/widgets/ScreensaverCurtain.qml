import QtQuick
import qs.services
import qs.modules.common

/**
 * What the screensaver draws on one screen: Toren's name, the time and nothing
 * else, on black. Any key, click or pointer movement ends it on every screen.
 * The desktop shows it in its own window and the lock screen on its surface,
 * because nothing outside the lock can be drawn above it.
 */
Rectangle {
    id: root
    signal dismissed()

    color: "black"
    focus: true
    Component.onCompleted: root.forceActiveFocus()

    Keys.onPressed: event => {
        event.accepted = true;
        // The key that started it may still be held down.
        if (!event.isAutoRepeat)
            root.dismissed();
    }

    Column {
        anchors.centerIn: parent
        spacing: 18

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: [
                "  _____ ___  ____  _____ _   _",
                " |_   _/ _ \\|  _ \\| ____| \\ | |",
                "   | || | | | |_) |  _| |  \\| |",
                "   | || |_| |  _ <| |___| |\\  |",
                "   |_| \\___/|_| \\_\\_____|_| \\_|"
            ].join("\n")
            color: "white"
            opacity: 0.9
            textFormat: Text.PlainText
            font.family: "monospace"
            font.pixelSize: 16
            font.bold: true
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: `${DateTime.time} · ${DateTime.collapsedCalendarFormat}`
            color: "white"
            opacity: 0.9
            textFormat: Text.PlainText
            font.family: "monospace"
            font.pixelSize: 16
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Translation.tr("Press any key to exit")
            color: "white"
            opacity: 0.55
            textFormat: Text.PlainText
            font.family: "monospace"
            font.pixelSize: 14
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.BlankCursor
        // Where the pointer already was is not a movement, and neither is a
        // nudge of the table.
        property point start: Qt.point(-1, -1)
        onPositionChanged: mouse => {
            if (start.x < 0)
                start = Qt.point(mouse.x, mouse.y);
            else if (Math.abs(mouse.x - start.x) + Math.abs(mouse.y - start.y) > 12)
                root.dismissed();
        }
        onPressed: root.dismissed()
        onWheel: root.dismissed()
    }
}
