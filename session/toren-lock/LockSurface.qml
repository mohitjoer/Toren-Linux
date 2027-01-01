import QtQuick
import QtQuick.Effects

// The lock surface itself. Plain QtQuick, so it can be loaded by qmltestrunner
// and by a desktop that is not the Toren shell. It owns no PAM and no compositor
// state: it draws, asks for an unlock, and reports power actions upward.
//
// The time is at the top, the person and their password at the bottom, and the
// picture is left alone between them.
Item {
    id: root

    property string wallpaper: ""
    property string userName: ""
    property string face: ""
    property color accent: "#ffffff"
    property string timeFormat: "hh:mm"
    property int battery: -1
    property bool charging: false
    property string message: ""
    property bool failed: false
    property bool busy: false
    property bool canSuspend: true
    property bool canReboot: true
    property bool canPowerOff: true

    signal unlockRequested(string password)
    signal powerRequested(string action)

    readonly property real u: Math.max(1, height / 900)
    readonly property real fieldWidth: Math.min(width - 80 * u, 300 * u)
    readonly property string faceUrl: root.face === "" || root.face.indexOf("file://") === 0 ? root.face : "file://" + root.face
    readonly property color ink: "#f7f7f8"
    readonly property color glass: "#59101214"
    readonly property color glassHover: "#8c202226"
    readonly property color alarm: "#ff8f86"
    readonly property string uiFont: "Inter"
    readonly property string iconFont: "Material Symbols Rounded"
    // Without the icon font its names would be drawn as words.
    readonly property bool icons: Qt.fontFamilies().indexOf(root.iconFont) >= 0

    function focusField() {
        field.forceActiveFocus();
    }
    function submit() {
        if (!root.busy)
            root.unlockRequested(field.text);
    }

    onFailedChanged: {
        if (failed) {
            field.text = "";
            field.forceActiveFocus();
            shake.restart();
        }
    }
    onBusyChanged: {
        if (!busy)
            field.forceActiveFocus();
    }

    Wallpaper {
        anchors.fill: parent
        path: root.wallpaper
    }

    // Keeps the clock and the password legible on any picture.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#8c000000" }
            GradientStop { position: 0.38; color: "#1f000000" }
            GradientStop { position: 0.55; color: "#26000000" }
            GradientStop { position: 1.0; color: "#bf000000" }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: field.forceActiveFocus()
    }

    // ── the time ─────────────────────────────────────────────────────────
    Column {
        anchors {
            top: parent.top
            topMargin: Math.round(parent.height * 0.1)
            horizontalCenter: parent.horizontalCenter
        }

        Label {
            id: date
            anchors.horizontalCenter: parent.horizontalCenter
            color: root.accent
            font.pixelSize: Math.round(root.u * 21)
            font.weight: Font.DemiBold
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Math.round(root.u * 10)
            Label {
                id: clock
                objectName: "clockTime"
                font.pixelSize: Math.round(root.u * 128)
                font.weight: Font.DemiBold
                font.letterSpacing: -root.u * 4
                font.features: ({ "tnum": 1 })
            }
            Label {
                id: half
                objectName: "clockHalf"
                visible: text !== ""
                anchors.baseline: clock.baseline
                font.pixelSize: Math.round(root.u * 30)
                font.weight: Font.Medium
                opacity: 0.8
            }
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.tick()
    }
    onTimeFormatChanged: tick()
    function tick() {
        var now = new Date();
        // "1:34 pm" is drawn as a large 1:34 and a small pm
        var said = Qt.formatTime(now, root.timeFormat).match(/^(.*?)\s*([ap]m)?$/i);
        clock.text = said[1];
        half.text = said[2] || "";
        date.text = Qt.formatDate(now, "dddd, d MMMM");
    }

    // ── the person ───────────────────────────────────────────────────────
    Column {
        anchors {
            bottom: parent.bottom
            bottomMargin: Math.round(root.u * 64)
            horizontalCenter: parent.horizontalCenter
        }
        spacing: Math.round(root.u * 14)

        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.round(root.u * 92)
            height: width

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: root.glass
                visible: picture.status !== Image.Ready
                Label {
                    objectName: "faceInitial"
                    anchors.centerIn: parent
                    text: root.userName.charAt(0).toUpperCase()
                    font.pixelSize: Math.round(root.u * 36)
                    font.weight: Font.Medium
                }
            }
            Image {
                id: picture
                objectName: "facePicture"
                anchors.fill: parent
                source: root.faceUrl
                sourceSize: Qt.size(256, 256)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                visible: false
            }
            MultiEffect {
                anchors.fill: parent
                source: picture
                visible: picture.status === Image.Ready
                maskEnabled: true
                maskSource: disc
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
            Rectangle {
                id: disc
                anchors.fill: parent
                radius: width / 2
                visible: false
                layer.enabled: true
            }
            // A ring in the wallpaper's colour, like the desktop's frame line
            Rectangle {
                anchors.fill: parent
                anchors.margins: -Math.round(root.u * 4)
                radius: width / 2
                color: "transparent"
                border.width: Math.max(1, Math.round(root.u * 1.5))
                border.color: root.accent
                opacity: 0.7
            }
        }

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: text !== ""
            text: root.userName
            font.pixelSize: Math.round(root.u * 19)
            font.weight: Font.DemiBold
        }

        Rectangle {
            id: capsule
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.fieldWidth
            height: Math.round(root.u * 46)
            radius: height / 2
            color: root.glass
            border.width: 1
            border.color: root.failed ? root.alarm : field.text !== "" ? root.accent : "#4dffffff"
            Behavior on border.color { ColorAnimation { duration: 150 } }
            transform: Translate { id: nudge }

            SequentialAnimation {
                id: shake
                NumberAnimation { target: nudge; property: "x"; to: -10 * root.u; duration: 50 }
                NumberAnimation { target: nudge; property: "x"; to: 8 * root.u; duration: 70 }
                NumberAnimation { target: nudge; property: "x"; to: -5 * root.u; duration: 60 }
                NumberAnimation { target: nudge; property: "x"; to: 0; duration: 60 }
            }

            TextInput {
                id: field
                objectName: "passwordField"
                anchors {
                    left: parent.left; top: parent.top; bottom: parent.bottom; right: go.left
                    leftMargin: Math.round(root.u * 20); rightMargin: Math.round(root.u * 8)
                }
                verticalAlignment: TextInput.AlignVCenter
                color: root.ink
                font.family: root.uiFont
                font.pixelSize: Math.round(root.u * 16)
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData
                passwordCharacter: "•"
                selectionColor: "#66ffffff"
                selectedTextColor: root.ink
                clip: true
                focus: true
                enabled: !root.busy
                onAccepted: root.submit()
                Keys.onEscapePressed: event => {
                    text = "";
                    event.accepted = true;
                }
                Component.onCompleted: forceActiveFocus()
            }

            Label {
                anchors.left: field.left
                anchors.verticalCenter: parent.verticalCenter
                visible: field.text === ""
                text: root.busy ? "Signing in…" : "Password"
                color: "#a6ffffff"
                font.pixelSize: Math.round(root.u * 16)
            }

            // The arrow is there once there is something to send
            Rectangle {
                id: go
                objectName: "unlockButton"
                anchors { right: parent.right; rightMargin: Math.round(root.u * 5); verticalCenter: parent.verticalCenter }
                width: Math.round(root.u * 36)
                height: width
                radius: width / 2
                color: goMouse.containsMouse ? Qt.lighter(root.accent, 1.08) : root.accent
                opacity: field.text !== "" && !root.busy ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 120 } }
                Label {
                    anchors.centerIn: parent
                    text: root.icons ? "arrow_forward" : "›"
                    color: "#16181a"
                    font.family: root.icons ? root.iconFont : root.uiFont
                    font.pixelSize: Math.round(root.u * 20)
                }
                MouseArea {
                    id: goMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.submit()
                }
            }
        }

        // Keeps its height, so nothing moves when a message comes or goes
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: note.implicitWidth
            height: Math.round(root.u * 18)
            Label {
                id: note
                anchors.centerIn: parent
                text: root.message
                color: root.failed ? root.alarm : "#d9ffffff"
                font.pixelSize: Math.round(root.u * 14)
            }
        }
    }

    // ── the machine ──────────────────────────────────────────────────────
    Row {
        objectName: "battery"
        visible: root.battery >= 0
        anchors {
            left: parent.left
            bottom: parent.bottom
            leftMargin: Math.round(root.u * 32)
            bottomMargin: Math.round(root.u * 26)
        }
        height: Math.round(root.u * 42)
        spacing: Math.round(root.u * 10)
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(root.u * 28)
            height: Math.round(root.u * 14)
            radius: height * 0.3
            color: "transparent"
            border.width: Math.max(1, Math.round(root.u * 1.2))
            border.color: "#b3ffffff"
            Rectangle {
                readonly property real gap: Math.round(root.u * 3)
                x: gap; y: gap
                width: Math.max(2, (parent.width - 2 * gap) * root.battery / 100)
                height: parent.height - 2 * gap
                radius: height * 0.25
                color: root.battery <= 15 && !root.charging ? root.alarm : root.charging ? root.accent : root.ink
            }
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: root.battery + "%" + (root.charging ? (root.battery >= 100 ? ", plugged in" : ", charging") : "")
            font.pixelSize: Math.round(root.u * 14)
            font.weight: Font.Medium
        }
    }

    Row {
        anchors {
            right: parent.right
            bottom: parent.bottom
            rightMargin: Math.round(root.u * 30)
            bottomMargin: Math.round(root.u * 26)
        }
        spacing: Math.round(root.u * 10)

        PowerButton {
            objectName: "power-suspend"
            text: "Sleep"
            icon: "bedtime"
            action: "suspend"
            visible: root.canSuspend
            onAct: root.powerRequested(action)
        }
        PowerButton {
            objectName: "power-reboot"
            text: "Restart"
            icon: "restart_alt"
            action: "reboot"
            visible: root.canReboot
            onAct: root.powerRequested(action)
        }
        PowerButton {
            objectName: "power-poweroff"
            text: "Shut down"
            icon: "power_settings_new"
            action: "poweroff"
            visible: root.canPowerOff
            onAct: root.powerRequested(action)
        }
    }

    component Label: Text {
        color: root.ink
        textFormat: Text.PlainText
        font.family: root.uiFont
    }

    // A round icon that says what it does above it while pointed at; the word
    // itself on a system without the icon font.
    component PowerButton: Item {
        id: button
        property string text: ""
        property string icon: ""
        property string action: ""
        signal act()
        implicitWidth: root.icons ? implicitHeight : word.implicitWidth + Math.round(root.u * 28)
        implicitHeight: Math.round(root.u * 42)
        Accessible.role: Accessible.Button
        Accessible.name: button.text

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: mouse.containsMouse ? root.glassHover : root.glass
            border.width: 1
            border.color: mouse.containsMouse ? root.accent : "#33ffffff"
        }
        Label {
            id: word
            anchors.centerIn: parent
            text: root.icons ? button.icon : button.text
            font.family: root.icons ? root.iconFont : root.uiFont
            font.pixelSize: Math.round(root.u * (root.icons ? 20 : 13))
        }
        Label {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.top; bottomMargin: Math.round(root.u * 8) }
            visible: root.icons && mouse.containsMouse
            text: button.text
            font.pixelSize: Math.round(root.u * 13)
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.act()
        }
    }
}
