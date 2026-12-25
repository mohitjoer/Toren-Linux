import QtQuick

// The screensaver over the lock: Toren's name and the time on black. Any key,
// click or pointer movement ends it and shows the lock. It looks like the
// desktop's ScreensaverCurtain.qml, in plain QtQuick like the rest of this lock.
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

        Line {
            text: [
                "  _____ ___  ____  _____ _   _",
                " |_   _/ _ \\|  _ \\| ____| \\ | |",
                "   | || | | | |_) |  _| |  \\| |",
                "   | || |_| |  _ <| |___| |\\  |",
                "   |_| \\___/|_| \\_\\_____|_| \\_|"
            ].join("\n")
            font.bold: true
        }
        Line { id: stamp }
        Line {
            text: "Press any key to exit"
            opacity: 0.55
            font.pixelSize: 14
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: stamp.text = Qt.formatDateTime(new Date(), "hh:mm · ddd dd MMM")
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

    component Line: Text {
        anchors.horizontalCenter: parent.horizontalCenter
        color: "white"
        opacity: 0.9
        textFormat: Text.PlainText
        font.family: "monospace"
        font.pixelSize: 16
    }
}
