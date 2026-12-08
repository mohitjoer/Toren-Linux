pragma ComponentBehavior: Bound

import QtQuick

// Login screen: clock, the person, a password, and a settings menu.
// Power and battery sit at the top right. SDDM injects `sddm`, `userModel`
// and `sessionModel`. Plain QtQuick only.
Rectangle {
    id: root

    color: "#07080c"

    readonly property real u: Math.max(1, height / 900)
    readonly property real fieldWidth: Math.min(width - 80 * u, 400 * u)
    // SDDM has no daemon to talk to under --test-mode, so login is a no-op there.
    property bool testMode: Qt.application.arguments.indexOf("--test-mode") >= 0

    property string userName: ""
    property string userLabel: ""
    property string userFace: ""
    property var sessions: []
    property int sessionPos: 0
    property string message: ""
    property bool failed: false
    property bool settingsOpen: false

    // -1 hides the indicator (desktop, or sysfs unreadable). Tests and previews
    // set these directly; the timer fills them from /sys when it can.
    property int chargePercent: -1
    property string chargeStatus: ""
    readonly property bool chargeCharging: chargeStatus.toLowerCase() === "charging"
    property bool chargeSysBlocked: false

    // SDDM lists sessions alphabetically. Toren goes first and is preselected,
    // so the greeter never makes the user hunt for the desktop they installed.
    function rebuild() {
        var toren = []
        var rest = []
        for (var i = 0; i < probe.count; ++i) {
            var s = probe.itemAt(i)
            if (!s)
                continue
            if (/(^|\/)toren\.desktop$/.test(s.file))
                toren.push({ row: i, name: s.name })
            else
                rest.push({ row: i, name: s.name })
        }
        sessions = toren.concat(rest)
        sessionPos = 0
    }

    function login() {
        failed = true
        if (userName === "")
            message = qsTr("Choose a user")
        else if (sessions.length === 0)
            message = qsTr("No desktop session is installed")
        else if (testMode)
            message = qsTr("Test mode: nothing was sent")
        else {
            failed = false
            message = qsTr("Signing in…")
            sddm.login(userName, password.text, sessions[sessionPos].row)
        }
    }

    function selectUser(name, label, face) {
        userName = name
        userLabel = label
        userFace = face
    }

    function considerUser(index, name, label, face) {
        if (name === userModel.lastUser || (index === 0 && userName === ""))
            selectUser(name, label || name, face)
    }

    function closeSettings() {
        settingsOpen = false
        password.forceActiveFocus()
    }

    // Qt refuses file:// XMLHttpRequest unless QML_XHR_ALLOW_FILE_READ=1.
    // SDDM passes that in through GreeterEnvironment. A refused read, or no
    // battery, leaves chargePercent at -1 and the indicator stays hidden.
    function readSys(rel) {
        if (chargeSysBlocked)
            return ""
        try {
            var xhr = new XMLHttpRequest()
            xhr.open("GET", "file:///sys/class/power_supply/" + rel, false)
            xhr.send()
            var body = xhr.responseText ? xhr.responseText.trim() : ""
            if (xhr.status === 200 || (xhr.status === 0 && body !== ""))
                return body
        } catch (e) {
            var msg = "" + e
            if (msg.indexOf("Invalid state") >= 0 || msg.indexOf("disabled") >= 0)
                chargeSysBlocked = true
        }
        return ""
    }

    function pollCharge() {
        var names = ["BAT0", "BAT1", "BAT2", "BATT", "CMB0", "battery"]
        for (var i = 0; i < names.length; ++i) {
            var cap = readSys(names[i] + "/capacity")
            if (cap === "")
                continue
            var n = parseInt(cap, 10)
            if (isNaN(n))
                continue
            chargePercent = Math.max(0, Math.min(100, n))
            chargeStatus = readSys(names[i] + "/status")
            return
        }
        if (!chargeSysBlocked) {
            chargePercent = -1
            chargeStatus = ""
        }
    }

    Keys.onEscapePressed: function(event) {
        if (settingsOpen) {
            closeSettings()
            event.accepted = true
        } else if (testMode && Window.window) {
            Window.window.close()
        }
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            // Clear the field first: editing it clears the message.
            password.text = ""
            root.failed = true
            root.message = qsTr("Incorrect password")
            password.forceActiveFocus()
        }
    }

    Connections {
        target: sddm
        // SDDM's greeter protocol: a successful login is acknowledged by the
        // daemon and the greeter is then closed by SDDM itself, so there is
        // nothing for the surface to do here beyond staying out of the way.
        function onLoginSucceeded() {
            root.message = qsTr("Signing in…")
        }
        // SDDM forwards messages from PAM (for example "Caps Lock is on").
        // SDDM 0.21 emits one argument (type is undefined); treat an explicit
        // type 0 as informational and avoid styling 1-arg info as an error.
        function onInformationMessage(message, type) {
            root.message = message
            root.failed = (type !== undefined && type !== 0)
        }
    }

    QtObject {
        id: clock
        property date now: new Date()
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: clock.now = new Date()
    }

    Timer {
        interval: 15000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.pollCharge()
    }

    Repeater {
        id: probe
        model: sessionModel
        delegate: Item {
            required property string name
            required property string file
        }
        onItemAdded: Qt.callLater(root.rebuild)
        onItemRemoved: Qt.callLater(root.rebuild)
    }

    // Picks the remembered user even while the settings menu is closed.
    Repeater {
        model: userModel
        delegate: Item {
            required property int index
            required property string name
            required property string realName
            required property string icon
            width: 0
            height: 0
            Component.onCompleted: root.considerUser(index, name, realName || name, icon)
        }
    }

    Image {
        anchors.fill: parent
        source: "file:///usr/share/toren/backgrounds/eva-berserk.jpg"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#c20c0e14" }
            GradientStop { position: 0.34; color: "#4a101218" }
            GradientStop { position: 0.58; color: "#5c12141c" }
            GradientStop { position: 1.0; color: "#e006070c" }
        }
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "#59000000" }
            GradientStop { position: 0.18; color: "#00000000" }
            GradientStop { position: 0.82; color: "#00000000" }
            GradientStop { position: 1.0; color: "#59000000" }
        }
    }

    Item {
        id: clockBlock
        anchors.top: parent.top
        anchors.topMargin: 40 * root.u
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(clockTime.implicitWidth, clockDate.implicitWidth)
        height: clockTime.implicitHeight + clockDate.implicitHeight

        Text {
            id: clockTime
            objectName: "clockTime"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            text: Qt.formatTime(clock.now, "HH:mm")
            color: "#ffffff"
            font.pixelSize: 76 * root.u
            font.weight: Font.Bold
            font.letterSpacing: -1.2 * root.u
        }
        Text {
            id: clockDate
            objectName: "clockDate"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: clockTime.bottom
            text: Qt.formatDate(clock.now, "dddd, MMMM d")
            color: "#d4d4dc"
            font.pixelSize: 18 * root.u
            font.weight: Font.Normal
            font.letterSpacing: 0.4 * root.u
        }
    }

    Column {
        id: identity
        anchors.centerIn: parent
        width: root.fieldWidth
        spacing: 14 * root.u

        Item {
            width: parent.width
            height: avatar.height

            Avatar {
                id: avatar
                anchors.horizontalCenter: parent.horizontalCenter
                unit: root.u
                label: root.userLabel
                face: root.userFace
            }
        }

        Text {
            objectName: "userLabel"
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.userLabel
            color: "#ffffff"
            font.pixelSize: 22 * root.u
            font.weight: Font.Medium
        }

        Rectangle {
            id: passwordPill
            objectName: "passwordPill"
            width: parent.width
            height: 54 * root.u
            radius: height / 2
            color: password.activeFocus ? "#34ffffff" : (pillHover.hovered ? "#2affffff" : "#1cffffff")
            border.width: password.activeFocus || submit.activeFocus ? 1.5 : 1
            border.color: (password.activeFocus || submit.activeFocus) ? "#f7f7f8" : (pillHover.hovered ? "#8cffffff" : "#52ffffff")

            Behavior on color {
                ColorAnimation { duration: 180 }
            }
            Behavior on border.color {
                ColorAnimation { duration: 180 }
            }

            HoverHandler {
                id: pillHover
            }

            TextInput {
                id: password
                anchors.left: parent.left
                anchors.right: submit.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.leftMargin: 22 * root.u
                anchors.rightMargin: 8 * root.u
                verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData
                color: "#ffffff"
                font.pixelSize: 17 * root.u
                selectionColor: "#88ffffff"
                selectedTextColor: "#141418"
                focus: true
                clip: true
                selectByMouse: true
                onAccepted: root.login()
                // Typing again clears the last error.
                onTextChanged: if (root.failed) root.message = ""
            }
            Text {
                objectName: "passwordHint"
                z: -1
                anchors.fill: password
                verticalAlignment: Text.AlignVCenter
                visible: password.text === ""
                text: qsTr("Password")
                color: "#9b9ba6"
                font.pixelSize: 17 * root.u
            }

            Rectangle {
                id: submit
                anchors.right: parent.right
                anchors.rightMargin: 6 * root.u
                anchors.verticalCenter: parent.verticalCenter
                width: 42 * root.u
                height: width
                radius: width / 2
                color: submitArea.pressed ? "#d5d5db" : (submitArea.containsMouse ? "#ffffff" : "#f2f2f4")
                border.width: activeFocus ? 2 : 0
                border.color: "#1c1c22"
                activeFocusOnTab: true

                Behavior on color {
                    ColorAnimation { duration: 140 }
                }

                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Log in")

                Canvas {
                    anchors.centerIn: parent
                    width: 16 * root.u
                    height: width
                    antialiasing: true
                    onPaint: {
                        var ctx = getContext("2d")
                        if (!ctx)
                            return
                        ctx.clearRect(0, 0, width, height)
                        ctx.save()
                        ctx.scale(width / 16, height / 16)
                        ctx.strokeStyle = "#1c1c22"
                        ctx.lineWidth = 1.7
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        ctx.beginPath()
                        ctx.moveTo(3, 8)
                        ctx.lineTo(12.2, 8)
                        ctx.moveTo(8.2, 3.6)
                        ctx.lineTo(12.6, 8)
                        ctx.lineTo(8.2, 12.4)
                        ctx.stroke()
                        ctx.restore()
                    }
                    Component.onCompleted: requestPaint()
                }

                MouseArea {
                    id: submitArea
                    objectName: "submitLogin"
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.login()
                }

                Keys.onReturnPressed: root.login()
                Keys.onEnterPressed: root.login()
                Keys.onSpacePressed: root.login()
            }
        }

        Item {
            width: parent.width
            height: Math.max(statusText.implicitHeight, 22 * root.u)

            Text {
                id: statusText
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: root.message
                color: root.failed ? "#ff8f86" : "#dedee6"
                font.pixelSize: 14 * root.u
            }
        }
    }

    Rectangle {
        id: utility
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 22 * root.u
        anchors.rightMargin: 24 * root.u
        height: 34 * root.u
        width: utilityRow.implicitWidth + 16 * root.u
        radius: height / 2
        color: "#3812141c"
        border.width: 1
        border.color: "#26ffffff"

        Row {
            id: utilityRow
            anchors.centerIn: parent
            spacing: 0

            Item {
                width: batteryPill.visible ? 10 * root.u : 4 * root.u
                height: 1
            }

            Item {
                id: batteryPill
                objectName: "batteryPill"
                visible: root.chargePercent >= 0
                width: batteryGlyph.width + 6 * root.u + batteryPercent.implicitWidth
                height: 26 * root.u

                Canvas {
                    id: batteryGlyph
                    objectName: "batteryGlyph"
                    property int level: Math.max(0, root.chargePercent)
                    property bool showBolt: root.chargeCharging
                    width: 20 * root.u
                    height: 10.5 * root.u
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    antialiasing: true
                    renderTarget: Canvas.Image
                    canvasSize: Qt.size(Math.max(2, Math.round(width * 2)), Math.max(2, Math.round(height * 2)))
                    onLevelChanged: requestPaint()
                    onShowBoltChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onCanvasSizeChanged: requestPaint()
                    onVisibleChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        if (!ctx || width < 1)
                            return
                        ctx.setTransform(1, 0, 0, 1, 0, 0)
                        ctx.clearRect(0, 0, Math.max(width, canvasSize.width), Math.max(height, canvasSize.height))
                        ctx.save()
                        var stroke = 1.2
                        var nubW = 1.7
                        var nubH = 3.15
                        var x = 0.95
                        var y = 0.95
                        var bw = width - nubW - 1.2 - x
                        var bh = height - y * 2
                        var radius = Math.min(2.35, bh / 2 - 0.4)

                        function traceRound(rx, ry, rw, rh, rr) {
                            var cap = Math.min(rr, rw / 2, rh / 2)
                            ctx.beginPath()
                            ctx.moveTo(rx + cap, ry)
                            ctx.arcTo(rx + rw, ry, rx + rw, ry + rh, cap)
                            ctx.arcTo(rx + rw, ry + rh, rx, ry + rh, cap)
                            ctx.arcTo(rx, ry + rh, rx, ry, cap)
                            ctx.arcTo(rx, ry, rx + rw, ry, cap)
                            ctx.closePath()
                        }

                        ctx.lineWidth = stroke
                        ctx.lineJoin = "round"
                        ctx.lineCap = "round"
                        ctx.strokeStyle = "#e6e6ee"
                        ctx.fillStyle = "#e6e6ee"
                        traceRound(x, y, bw, bh, radius)
                        ctx.stroke()

                        var nx = x + bw - 0.25
                        var ny = y + (bh - nubH) / 2
                        traceRound(nx, ny, nubW, nubH, nubH / 2)
                        ctx.fill()

                        var pct = Math.max(0, Math.min(100, batteryGlyph.level))
                        var pad = 1.45
                        var ix = x + pad
                        var iy = y + pad
                        var ih = bh - pad * 2
                        var iw = (bw - pad * 2) * (pct / 100)
                        if (iw > 0.7) {
                            ctx.fillStyle = pct < 10 ? "#ff5c4d" : (pct < 20 ? "#e8a23a" : "#e8e8ee")
                            traceRound(ix, iy, iw, ih, Math.min(1.15, ih / 2, iw / 2))
                            ctx.fill()
                        }

                        if (batteryGlyph.showBolt) {
                            var cx = x + bw * 0.48
                            var cy = height * 0.5
                            var s = height / 10.5
                            ctx.fillStyle = pct > 42 ? "#16181e" : "#ffe56a"
                            ctx.beginPath()
                            ctx.moveTo(cx + 1.05 * s, cy - 3.05 * s)
                            ctx.lineTo(cx - 1.45 * s, cy + 0.12 * s)
                            ctx.lineTo(cx - 0.12 * s, cy + 0.12 * s)
                            ctx.lineTo(cx - 0.72 * s, cy + 3.05 * s)
                            ctx.lineTo(cx + 1.55 * s, cy - 0.22 * s)
                            ctx.lineTo(cx + 0.18 * s, cy - 0.22 * s)
                            ctx.closePath()
                            ctx.fill()
                        }
                        ctx.restore()
                    }
                    Component.onCompleted: requestPaint()
                }

                Text {
                    id: batteryPercent
                    objectName: "batteryPercent"
                    anchors.left: batteryGlyph.right
                    anchors.leftMargin: 6 * root.u
                    anchors.verticalCenter: parent.verticalCenter
                    text: Math.max(0, root.chargePercent) + "%"
                    color: "#ececf2"
                    font.pixelSize: 12.5 * root.u
                    font.weight: Font.Medium
                }
            }

            Item {
                visible: batteryPill.visible
                width: 9 * root.u
                height: 1
            }

            Item {
                visible: batteryPill.visible
                width: 1
                height: 26 * root.u
                Rectangle {
                    anchors.centerIn: parent
                    width: 1
                    height: 14 * root.u
                    color: "#2effffff"
                }
            }

            Item {
                visible: batteryPill.visible
                width: 6 * root.u
                height: 1
            }

            Row {
                spacing: 2 * root.u

                Chip {
                    visible: sddm.canSuspend
                    text: qsTr("Sleep")
                    mark: "sleep"
                    quiet: true
                    onClicked: sddm.suspend()
                }
                Chip {
                    visible: sddm.canReboot
                    text: qsTr("Restart")
                    mark: "restart"
                    quiet: true
                    onClicked: sddm.reboot()
                }
                Chip {
                    visible: sddm.canPowerOff
                    text: qsTr("Shut down")
                    mark: "power"
                    quiet: true
                    onClicked: sddm.powerOff()
                }
            }

            Item {
                width: 4 * root.u
                height: 1
            }
        }
    }

    MouseArea {
        id: settingsScrim
        objectName: "settingsScrim"
        anchors.fill: parent
        z: 20
        enabled: root.settingsOpen
        visible: root.settingsOpen
        onClicked: root.closeSettings()
    }

    Rectangle {
        id: settingsMenu
        objectName: "settingsMenu"
        z: 30
        visible: root.settingsOpen
        anchors.right: settingsButton.right
        anchors.bottom: settingsButton.top
        anchors.bottomMargin: 12 * root.u
        width: 296 * root.u
        height: menuBody.implicitHeight + 28 * root.u
        radius: 20 * root.u
        color: "#d014161e"
        border.width: 1
        border.color: "#73ffffff"

        Column {
            id: menuBody
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14 * root.u
            spacing: 8 * root.u

            Text {
                visible: userModel.count > 0
                text: qsTr("Profiles")
                color: "#a4a4ae"
                font.pixelSize: 11 * root.u
                font.weight: Font.Medium
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 1.1 * root.u
            }

            Column {
                visible: userModel.count > 0
                width: parent.width
                spacing: 6 * root.u

                Repeater {
                    model: userModel
                    delegate: Chip {
                        required property int index
                        required property string name
                        required property string realName
                        required property string icon
                        width: 268 * root.u
                        height: 36 * root.u
                        text: realName || name
                        face: icon
                        active: name === root.userName
                        onClicked: {
                            root.selectUser(name, realName || name, icon)
                            root.closeSettings()
                        }
                    }
                }
            }

            Rectangle {
                visible: userModel.count > 0 && root.sessions.length > 0
                width: parent.width
                height: 1
                color: "#33ffffff"
            }

            Text {
                visible: root.sessions.length > 0
                text: qsTr("Desktop")
                color: "#a4a4ae"
                font.pixelSize: 11 * root.u
                font.weight: Font.Medium
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 1.1 * root.u
            }

            Column {
                visible: root.sessions.length > 0
                width: parent.width
                spacing: 6 * root.u

                Repeater {
                    model: root.sessions
                    delegate: Chip {
                        required property int index
                        required property var modelData
                        width: 268 * root.u
                        height: 36 * root.u
                        text: modelData.name
                        active: index === root.sessionPos
                        onClicked: {
                            root.sessionPos = index
                            root.closeSettings()
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: settingsButton
        objectName: "settingsButton"
        z: 40
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 28 * root.u
        width: 48 * root.u
        height: width
        radius: width / 2
        color: root.settingsOpen || gearHover.hovered ? "#3dffffff" : "#1cffffff"
        border.width: root.settingsOpen || activeFocus ? 1.5 : 1
        border.color: root.settingsOpen || activeFocus ? "#f4f4f6" : "#52ffffff"
        activeFocusOnTab: true

        Behavior on color {
            ColorAnimation { duration: 140 }
        }

        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Settings")

        HoverHandler {
            id: gearHover
        }

        Canvas {
            anchors.centerIn: parent
            width: 18 * root.u
            height: width
            antialiasing: true
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                if (!ctx)
                    return
                ctx.clearRect(0, 0, width, height)
                ctx.save()
                ctx.scale(width / 16, height / 16)
                ctx.fillStyle = "#f4f4f6"
                ctx.strokeStyle = "#f4f4f6"
                ctx.lineWidth = 1.35
                for (var i = 0; i < 8; ++i) {
                    var a = i * Math.PI / 4
                    ctx.beginPath()
                    ctx.save()
                    ctx.translate(8, 8)
                    ctx.rotate(a)
                    ctx.rect(-1.05, -7.05, 2.1, 2.35)
                    ctx.fill()
                    ctx.restore()
                }
                ctx.beginPath()
                ctx.arc(8, 8, 4.15, 0, Math.PI * 2)
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(8, 8, 1.55, 0, Math.PI * 2)
                ctx.stroke()
                ctx.restore()
            }
            Component.onCompleted: requestPaint()
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.settingsOpen = !root.settingsOpen
        }

        Keys.onReturnPressed: root.settingsOpen = !root.settingsOpen
        Keys.onEnterPressed: root.settingsOpen = !root.settingsOpen
        Keys.onSpacePressed: root.settingsOpen = !root.settingsOpen
    }

    component Avatar: Item {
        id: portrait

        property string label: ""
        property string face: ""
        property real unit: 1

        readonly property string initial: {
            var trimmed = label.trim()
            return trimmed.length === 0 ? "?" : trimmed.charAt(0).toUpperCase()
        }

        width: 96 * unit
        height: width

        Image {
            id: faceImage
            anchors.fill: parent
            visible: false
            asynchronous: true
            smooth: true
            fillMode: Image.PreserveAspectCrop
            source: portrait.face
            onStatusChanged: faceCanvas.requestPaint()
        }

        Canvas {
            id: faceCanvas
            anchors.fill: parent
            visible: faceImage.status === Image.Ready
            antialiasing: true
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                if (faceImage.status !== Image.Ready)
                    return
                var ctx = getContext("2d")
                if (!ctx)
                    return
                var iw = faceImage.implicitWidth
                var ih = faceImage.implicitHeight
                if (iw < 1 || ih < 1)
                    return
                ctx.clearRect(0, 0, width, height)
                ctx.save()
                ctx.beginPath()
                ctx.arc(width / 2, height / 2, width / 2, 0, Math.PI * 2)
                ctx.clip()
                var scale = Math.max(width / iw, height / ih)
                var sw = width / scale
                var sh = height / scale
                ctx.drawImage(faceImage, (iw - sw) / 2, (ih - sh) / 2, sw, sh, 0, 0, width, height)
                ctx.restore()
            }
        }

        Rectangle {
            objectName: "avatarFallback"
            anchors.fill: parent
            radius: width / 2
            visible: faceImage.status !== Image.Ready
            color: "#59424e63"

            Text {
                objectName: "avatarMark"
                anchors.centerIn: parent
                text: portrait.initial
                color: "#ffffff"
                font.pixelSize: Math.round(portrait.height * 0.38)
                font.weight: Font.Medium
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: "#80ffffff"
        }
    }
}
