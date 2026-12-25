//@ pragma UseQApplication
//@ pragma IconTheme Papirus-Dark
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_SCALE_FACTOR=1
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// The welcome tour, shown once after installing. session/toren-welcome starts
// it, holds the lock and writes the marker when it closes, so every way out
// (Finish, Skip, Escape, the compositor) just quits.
ShellRoot {
    id: root

    property int step: Math.max(0, Math.min(count - 1, Number(Quickshell.env("TOREN_WELCOME_STEP") || 0)))
    readonly property int count: 7
    readonly property bool first: step === 0
    readonly property bool last: step === count - 1

    readonly property color ink: Appearance.m3colors.m3onSurface
    readonly property color dim: Qt.alpha(ink, 0.72)
    readonly property color accent: Appearance.m3colors.m3primary
    readonly property color onAccent: Appearance.m3colors.m3onPrimary
    readonly property color paper: Appearance.m3colors.m3background
    readonly property color glass: Qt.alpha(Appearance.m3colors.m3surfaceContainerLowest, 0.6)
    readonly property color glassLit: Qt.alpha(Appearance.m3colors.m3surfaceContainerHigh, 0.8)
    readonly property string wallpaper: Config.options.background.wallpaperPath ? "file://" + Config.options.background.wallpaperPath : ""

    // Where the pointer is, -1 to 1 both ways; near things follow it, far ones do not.
    property real lookX: 0
    property real lookY: 0
    Behavior on lookX { SmoothedAnimation { duration: 500; velocity: -1 } }
    Behavior on lookY { SmoothedAnimation { duration: 500; velocity: -1 } }

    function run(argv: var): void { Quickshell.execDetached(argv); }
    function settings(page: string): void { root.run(["toren-shell", "hub", "open", page]); }
    function next(): void { if (root.last) Qt.quit(); else root.step++; }
    function back(): void { if (root.step > 0) root.step--; }

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        Config.readWriteDelay = 0;
    }

    // ---- Parts ------------------------------------------------------------

    component Txt: StyledText {
        color: root.ink
    }

    component Hint: StyledText {
        color: root.dim
        wrapMode: Text.WordWrap
    }

    // The four corner marks of whatever is chosen or pointed at
    component Corners: Item {
        id: corners
        property int arm: 12
        anchors.fill: parent
        Repeater {
            model: 4
            Item {
                required property int index
                x: index % 2 ? corners.width - width : 0
                y: index > 1 ? corners.height - height : 0
                width: corners.arm
                height: corners.arm
                Rectangle { width: parent.width; height: 2; y: parent.index > 1 ? parent.height - 2 : 0; color: root.accent }
                Rectangle { width: 2; height: parent.height; x: parent.index % 2 ? parent.width - 2 : 0; color: root.accent }
            }
        }
    }

    // A pane of glass. The panes of a step rise in one after the other.
    component Glass: Rectangle {
        id: pane
        property bool lit: false
        property int page: -1
        property int order: 0

        function enter(): void {
            if (pane.page !== root.step) return;
            pane.opacity = 0;
            shift.y = 34;
            rise.restart();
        }

        radius: 2
        color: lit ? root.glassLit : root.glass
        border.width: 1
        border.color: lit ? Qt.alpha(root.accent, 0.45) : Qt.alpha(root.ink, 0.16)
        Corners { visible: pane.lit }
        transform: Translate { id: shift }
        Behavior on color { ColorAnimation { duration: 160 } }
        Behavior on border.color { ColorAnimation { duration: 160 } }

        SequentialAnimation {
            id: rise
            PauseAnimation { duration: 90 + pane.order * 55 }
            ParallelAnimation {
                NumberAnimation { target: pane; property: "opacity"; to: 1; duration: 260 }
                NumberAnimation { target: shift; property: "y"; to: 0; duration: 480; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        Connections {
            target: root
            function onStepChanged(): void { pane.enter(); }
        }
        Component.onCompleted: {
            let p = parent;
            while (p && p.isPage !== true) p = p.parent;
            if (!p) return;
            page = p.index;
            order = p.panes++;
            enter();
        }
    }

    component PillButton: Rectangle {
        id: pill
        property string text
        property string icon: ""
        property bool primary: false
        property bool big: false
        signal clicked()

        implicitWidth: pillRow.implicitWidth + (big ? 56 : 36)
        implicitHeight: big ? 54 : 42
        radius: 2
        color: primary ? root.accent : (pillArea.containsMouse ? root.glassLit : root.glass)
        border.width: activeFocus ? 2 : (primary ? 0 : 1)
        border.color: activeFocus ? root.ink : pillArea.containsMouse ? Qt.alpha(root.accent, 0.6) : Qt.alpha(root.ink, 0.16)
        scale: pillArea.pressed ? 0.98 : 1
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: text
        Keys.onSpacePressed: clicked()
        Behavior on color { ColorAnimation { duration: 140 } }
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: 9
            MaterialSymbol {
                visible: pill.icon !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: pill.icon
                iconSize: pill.big ? 22 : 18
                color: pillText.color
            }
            StyledText {
                id: pillText
                anchors.verticalCenter: parent.verticalCenter
                text: pill.text
                font.pixelSize: pill.big ? 18 : 15
                font.weight: Font.DemiBold
                color: pill.primary ? root.onAccent : root.ink
            }
        }
        MouseArea {
            id: pillArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pill.clicked()
        }
    }

    // One of a few, with the choice sliding between them.
    component Choice: Glass {
        id: choice
        property var options: []
        property var value
        signal chosen(var value)
        readonly property int index: options.findIndex(o => o.value === value)
        readonly property real cell: (width - 10) / Math.max(1, options.length)

        Layout.fillWidth: true
        implicitHeight: 48
        radius: 2

        Rectangle {
            visible: choice.index >= 0
            x: 5 + choice.index * choice.cell
            y: 5
            width: choice.cell
            height: parent.height - 10
            radius: 2
            color: Qt.alpha(root.accent, 0.12)
            Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            Corners { arm: 8 }
        }
        Row {
            x: 5
            Repeater {
                model: choice.options
                Item {
                    id: option
                    required property var modelData
                    required property int index
                    readonly property bool on: index === choice.index
                    width: choice.cell
                    height: choice.height
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: modelData.label
                    Accessible.checked: on
                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: option.modelData.icon
                            iconSize: 17
                            color: optionText.color
                        }
                        StyledText {
                            id: optionText
                            anchors.verticalCenter: parent.verticalCenter
                            text: option.modelData.label
                            font.weight: option.on ? Font.DemiBold : Font.Normal
                            color: option.on ? root.accent : (optionArea.containsMouse ? root.ink : root.dim)
                        }
                    }
                    MouseArea {
                        id: optionArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: choice.chosen(option.modelData.value)
                    }
                }
            }
        }
    }

    // A tile that opens something: a big icon over a name and a line.
    component Tile: Glass {
        id: tile
        property string icon: ""        // a symbol, also when the app's own icon is missing
        property string appIcon: ""
        readonly property string appIconPath: appIcon !== "" ? Quickshell.iconPath(appIcon, true) : ""
        property string title
        property string line
        property var command: []

        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 1
        Layout.maximumHeight: 190
        implicitHeight: 160
        lit: tileArea.containsMouse || activeFocus
        scale: tileArea.pressed ? 0.99 : 1
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: title + ". " + line
        Keys.onSpacePressed: root.run(command)
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 2
            Item {
                implicitWidth: 60
                implicitHeight: 60
                Rectangle {
                    visible: tile.appIconPath === ""
                    anchors.fill: parent
                    radius: 2
                    color: Appearance.m3colors.m3primaryContainer
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: tile.icon
                        iconSize: 28
                        color: Appearance.m3colors.m3onPrimaryContainer
                    }
                }
                IconImage {
                    visible: tile.appIconPath !== ""
                    anchors.fill: parent
                    source: tile.appIconPath
                }
            }
            Item { Layout.fillHeight: true }
            Txt {
                Layout.fillWidth: true
                text: tile.title
                font.pixelSize: 18
                font.weight: Font.Bold
                elide: Text.ElideRight
            }
            Hint {
                Layout.fillWidth: true
                text: tile.line
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
        MaterialSymbol {
            anchors { top: parent.top; right: parent.right; margins: 16 }
            text: "arrow_outward"
            iconSize: 20
            color: root.accent
            opacity: tileArea.containsMouse ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
        }
        MouseArea {
            id: tileArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.run(tile.command)
        }
    }

    // A key with a side, so that it looks like one.
    component Key: Item {
        id: key
        property string label
        readonly property string shown: ({ "comma": ",", "Return": "Enter", "Escape": "Esc" })[label] ?? label
        implicitWidth: Math.max(38, keyText.implicitWidth + 22)
        implicitHeight: 40
        Rectangle {
            anchors.fill: parent
            radius: 2
            color: Qt.alpha(root.accent, 0.35)
        }
        Rectangle {
            width: parent.width
            height: parent.height - 2
            radius: 2
            color: root.paper
            border.width: 1
            border.color: Qt.alpha(root.accent, 0.35)
            StyledText {
                id: keyText
                anchors.centerIn: parent
                text: key.shown
                font.family: Appearance.font.family.monospace
                font.pixelSize: 14
                color: root.accent
            }
        }
    }

    component Combo: Glass {
        id: combo
        property var keys: []
        property string title
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 1
        Layout.maximumHeight: 68
        implicitHeight: 60
        lit: comboHover.hovered
        HoverHandler { id: comboHover }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 16
            spacing: 6
            Repeater {
                model: combo.keys
                Key { required property string modelData; label: modelData }
            }
            Txt {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                horizontalAlignment: Text.AlignRight
                text: combo.title
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
        }
    }

    // A step. Its words stand on the left, what it is about on the right.
    component Page: Item {
        id: page
        readonly property bool isPage: true
        property int panes: 0
        property int index
        property string title
        property string line
        property alias side: sideColumn.data
        default property alias content: body.data
        readonly property bool shown: root.step === index

        anchors.fill: parent
        visible: opacity > 0
        enabled: shown
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 240 } }

        RowLayout {
            anchors.fill: parent
            spacing: 44
            ColumnLayout {
                Layout.preferredWidth: 340
                Layout.maximumWidth: 340
                Layout.fillHeight: true
                spacing: 16
                transform: Translate {
                    x: page.shown ? 0 : (page.index < root.step ? -60 : 60)
                    Behavior on x { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                }
                Item { Layout.fillHeight: true }
                Eyebrow { index: page.index }
                Txt {
                    Layout.fillWidth: true
                    text: page.title
                    font.pixelSize: 56
                    font.weight: Font.Black
                    font.letterSpacing: -2.5
                    lineHeight: 0.88
                    wrapMode: Text.WordWrap
                }
                Hint {
                    Layout.fillWidth: true
                    text: page.line
                    font.pixelSize: 17
                    lineHeight: 1.2
                }
                ColumnLayout {
                    id: sideColumn
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    spacing: 10
                }
                Item { Layout.fillHeight: true }
            }
            ColumnLayout {
                id: body
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 12
            }
        }
    }

    // Toren's mask, large: it rises out of the floor behind a line of light,
    // glows in the accent colour and turns a little with the pointer.
    component Mask: Item {
        id: mask
        property bool live: true
        property real arrive: 0
        onLiveChanged: if (live) rising.restart()
        Component.onCompleted: if (live) rising.restart()

        NumberAnimation {
            id: rising
            target: mask
            property: "arrive"
            from: 0
            to: 1
            duration: 1300
            easing.type: Easing.OutCubic
        }

        Image {
            id: shape
            anchors.fill: parent
            source: Qt.resolvedUrl("assets/icons/toren-logo.svg")
            sourceSize: Qt.size(1100, 1100)
            fillMode: Image.PreserveAspectFit
            visible: false
            layer.enabled: true
        }
        Rectangle {
            id: paint
            anchors.fill: parent
            visible: false
            layer.enabled: true
            gradient: Gradient {
                GradientStop { position: 0.08; color: root.ink }
                GradientStop { position: 0.5; color: root.accent }
                GradientStop { position: 0.95; color: Qt.alpha(root.accent, 0.35) }
            }
        }

        // The light behind it, breathing
        MultiEffect {
            anchors.fill: parent
            source: shape
            colorization: 1
            colorizationColor: root.accent
            blurEnabled: true
            blur: 1
            blurMax: 64
            blurMultiplier: 1.6
            opacity: 0.55 * mask.arrive
            transform: Translate { x: root.lookX * 6; y: root.lookY * 6 }
            SequentialAnimation on scale {
                running: mask.live
                loops: Animation.Infinite
                NumberAnimation { from: 1; to: 1.07; duration: 2600; easing.type: Easing.InOutSine }
                NumberAnimation { from: 1.07; to: 1; duration: 2600; easing.type: Easing.InOutSine }
            }
        }

        Item {
            y: parent.height * (1 - mask.arrive)
            width: parent.width
            height: parent.height
            clip: mask.arrive < 1
            Item {
                y: -parent.y
                width: mask.width
                height: mask.height
                transform: [
                    Rotation { origin.x: mask.width / 2; origin.y: mask.height / 2; axis { x: 0; y: 1; z: 0 } angle: root.lookX * 13 },
                    Rotation { origin.x: mask.width / 2; origin.y: mask.height / 2; axis { x: 1; y: 0; z: 0 } angle: -root.lookY * 9 },
                    Translate { x: root.lookX * 20; y: root.lookY * 14 }
                ]
                MultiEffect {
                    anchors.fill: parent
                    source: paint
                    maskEnabled: true
                    maskSource: shape
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1
                }
            }
        }
        // The line it rises behind
        Rectangle {
            visible: mask.arrive > 0 && mask.arrive < 1
            y: parent.height * (1 - mask.arrive)
            width: parent.width
            height: 2
            color: root.accent
            opacity: Math.min(1, (1 - mask.arrive) * 6)
        }
    }

    // The first and the last step: large words, and the mask.
    component Hero: Item {
        id: hero
        readonly property bool isPage: true
        property int panes: 0
        property int index
        property string title
        property string line
        property real maskSize: 0.78
        default property alias content: heroBody.data
        readonly property bool shown: root.step === index

        anchors.fill: parent
        visible: opacity > 0
        enabled: shown
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 320 } }

        Mask {
            // The logo has a wide empty border, so its box reaches past the window.
            x: parent.width * 0.785 - width / 2
            y: (parent.height - height) / 2 + 14
            width: parent.width * hero.maskSize
            height: width
            live: hero.shown
        }

        ColumnLayout {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            width: parent.width * 0.56
            spacing: 16
            transform: Translate {
                x: (hero.shown ? 0 : (hero.index < root.step ? -80 : 80)) - root.lookX * 5
                y: -root.lookY * 4
            }

            Eyebrow { index: hero.index }
            Txt {
                Layout.fillWidth: true
                text: hero.title
                font.pixelSize: 88
                font.weight: Font.Black
                font.letterSpacing: -4
                lineHeight: 0.86
                wrapMode: Text.WordWrap
            }
            Hint {
                Layout.fillWidth: true
                Layout.maximumWidth: 440
                text: hero.line
                font.pixelSize: 19
                color: root.ink
                lineHeight: 1.25
            }
            ColumnLayout {
                id: heroBody
                Layout.fillWidth: true
                Layout.topMargin: 14
                spacing: 16
            }
        }
    }

    // 02 ---- : which step this is
    component Eyebrow: Row {
        property int index
        spacing: 14
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: "0" + (parent.index + 1)
            font.family: Appearance.font.family.monospace
            font.pixelSize: 15
            font.weight: Font.Bold
            color: root.accent
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 54
            height: 2
            color: root.accent
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: "TOREN"
            font.pixelSize: 13
            font.weight: Font.Bold
            font.letterSpacing: 5
            color: root.dim
        }
    }

    // A small desktop that shows the wallpaper and the bar as they are now.
    component MiniDesktop: Glass {
        id: mini
        readonly property bool vertical: Config.options.bar.vertical
        readonly property bool farSide: Config.options.bar.bottom
        readonly property int style: Config.options.bar.cornerStyle
        readonly property int gap: style === 1 ? 8 : 0
        readonly property int thick: 20

        radius: 2
        color: Qt.alpha(root.paper, 0.85)

        ClippingRectangle {
            id: screen
            anchors.fill: parent
            anchors.margins: 10
            radius: 2
            color: root.paper

            Image {
                anchors.fill: parent
                source: root.wallpaper
                sourceSize.width: 1280
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }

            // Two windows, side by side, that make room for the bar
            Repeater {
                model: 2
                Rectangle {
                    id: miniWin
                    required property int index
                    readonly property real room: mini.thick + mini.gap * 2 + 14
                    readonly property real leftRoom: mini.vertical && !mini.farSide ? room : 16
                    readonly property real rightRoom: mini.vertical && mini.farSide ? room : 16
                    readonly property real topRoom: !mini.vertical && !mini.farSide ? room : 16
                    readonly property real bottomRoom: !mini.vertical && mini.farSide ? room : 16
                    readonly property real half: (screen.width - leftRoom - rightRoom - 12) / 2
                    x: leftRoom + index * (half + 12)
                    y: topRoom
                    width: half
                    height: screen.height - topRoom - bottomRoom
                    radius: 2
                    color: Qt.alpha(Appearance.m3colors.m3surfaceContainer, 0.88)
                    border.width: index === 0 ? 2 : 1
                    border.color: index === 0 ? root.accent : Qt.alpha(root.ink, 0.15)
                    Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                    Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                    Behavior on width { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                    Behavior on height { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                    Column {
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                        spacing: 9
                        Repeater {
                            model: [0.5, 0.9, 0.75, 0.6]
                            Rectangle {
                                required property real modelData
                                required property int index
                                width: parent.width * modelData
                                height: 8
                                radius: 4
                                color: index === 0 ? root.accent : Qt.alpha(root.ink, 0.22)
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: miniBar
                x: mini.vertical && mini.farSide ? screen.width - width - mini.gap : mini.gap
                y: !mini.vertical && mini.farSide ? screen.height - height - mini.gap : mini.gap
                width: mini.vertical ? mini.thick : screen.width - mini.gap * 2
                height: mini.vertical ? screen.height - mini.gap * 2 : mini.thick
                radius: mini.style === 1 ? 4 : 0
                color: root.paper
                Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                Behavior on radius { NumberAnimation { duration: 200 } }
                Grid {
                    anchors.centerIn: parent
                    columns: mini.vertical ? 1 : 5
                    spacing: 7
                    Repeater {
                        model: 5
                        Rectangle {
                            required property int index
                            width: !mini.vertical && index === 0 ? 20 : 8
                            height: mini.vertical && index === 0 ? 20 : 8
                            radius: 4
                            color: index === 0 ? root.accent : Qt.alpha(root.ink, 0.35)
                        }
                    }
                }
            }
        }
    }

    // A phone whose message travels to the PC.
    component PhoneScene: Glass {
        id: scene
        readonly property bool live: page === root.step
        property real way: 0
        SequentialAnimation on way {
            running: scene.live
            loops: Animation.Infinite
            PauseAnimation { duration: 700 }
            NumberAnimation { from: 0; to: 1; duration: 1300; easing.type: Easing.InOutCubic }
            PauseAnimation { duration: 1700 }
            NumberAnimation { to: 0; duration: 0 }
        }

        // The phone
        Rectangle {
            id: handset
            x: 40
            anchors.verticalCenter: parent.verticalCenter
            width: 112
            height: Math.min(212, parent.height - 32)
            radius: 24
            color: root.paper
            border.width: 3
            border.color: Qt.alpha(root.ink, 0.45)
            ClippingRectangle {
                anchors.fill: parent
                anchors.margins: 7
                radius: 17
                color: "transparent"
                Image { anchors.fill: parent; source: root.wallpaper; sourceSize.height: 420; fillMode: Image.PreserveAspectCrop; asynchronous: true }
            }
            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 14; width: 9; height: 9; radius: 5; color: root.paper }
        }
        // The PC
        Rectangle {
            id: pc
            anchors { right: parent.right; rightMargin: 40; verticalCenter: parent.verticalCenter }
            width: 250
            height: 158
            radius: 16
            color: root.paper
            border.width: 3
            border.color: Qt.alpha(root.ink, 0.45)
            ClippingRectangle {
                anchors.fill: parent
                anchors.margins: 7
                radius: 10
                color: "transparent"
                Image { anchors.fill: parent; source: root.wallpaper; sourceSize.width: 500; fillMode: Image.PreserveAspectCrop; asynchronous: true }
            }
            Rectangle { anchors { top: parent.bottom; horizontalCenter: parent.horizontalCenter } width: 60; height: 12; color: Qt.alpha(root.ink, 0.35) }
            Rectangle { anchors { top: parent.bottom; topMargin: 12; horizontalCenter: parent.horizontalCenter } width: 110; height: 5; radius: 3; color: Qt.alpha(root.ink, 0.45) }
        }
        // The link between them
        Row {
            anchors.verticalCenter: parent.verticalCenter
            x: handset.x + handset.width + 14
            readonly property int dots: Math.max(1, Math.floor((pc.x - x - 8) / 16))
            Repeater {
                model: parent.dots
                Item {
                    required property int index
                    width: 16
                    height: 6
                    Rectangle {
                        width: 6; height: 6; radius: 3
                        color: root.accent
                        opacity: 0.25 + 0.75 * Math.max(0, 1 - Math.abs(parent.index / parent.parent.dots - scene.way) * 4)
                    }
                }
            }
        }
        // The message
        Rectangle {
            readonly property real from: handset.x + (handset.width - width) / 2
            readonly property real to: pc.x + pc.width - width - 16
            x: from + (to - from) * scene.way
            y: handset.y + 46 + (pc.y + 18 - handset.y - 46) * scene.way - Math.sin(scene.way * Math.PI) * 26
            width: 84 + 40 * scene.way
            height: 40
            radius: 2
            color: root.accent
            Row {
                anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                spacing: 8
                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "chat"; iconSize: 18; color: root.onAccent }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Rectangle { width: 34 + 34 * scene.way; height: 5; radius: 3; color: root.onAccent }
                    Rectangle { width: 24 + 24 * scene.way; height: 5; radius: 3; color: Qt.alpha(root.onAccent, 0.5) }
                }
            }
        }
    }

    // This computer makes an app for one phone, and hands it over while the step
    // is open. Shown once phones are switched on, and with no firewall in the way.
    component GetApp: Glass {
        id: get
        property var rows: []
        readonly property bool here: rows.length > 0
        readonly property int dot: here ? Math.floor(123 / (rows.length + 8)) : 0
        Layout.fillWidth: true
        visible: here

        Process {
            running: get.page === root.step
            command: ["sh", "-c", "toren firewall --json 2>/dev/null | jq -e '.on and (any(.services[]; .id == \"kdeconnect\" and .on) | not)' >/dev/null && exit 1; until toren-connect list >/dev/null 2>&1; do sleep 1; done; exec toren-connect app --json"]
            stdout: SplitParser {
                onRead: line => {
                    try {
                        const v = JSON.parse(line);
                        if (v.rows) get.rows = v.rows;
                    } catch (e) {
                        // Not a message.
                    }
                }
            }
            onExited: get.rows = []
        }
        implicitHeight: Math.max(148, inside.implicitHeight + 24)
        RowLayout {
            id: inside
            anchors { fill: parent; margins: 12 }
            spacing: 16
            // Dark on white, whatever the theme: cameras need it.
            Rectangle {
                Layout.preferredWidth: 123
                Layout.preferredHeight: 123
                color: "white"
                Accessible.role: Accessible.Graphic
                Accessible.name: Translation.tr("Code for the phone app")
                Shape {
                    anchors.centerIn: parent
                    width: get.rows.length * get.dot
                    height: width
                    ShapePath {
                        strokeWidth: -1
                        fillColor: "black"
                        PathSvg {
                            path: {
                                let d = "";
                                get.rows.forEach((row, y) => row.replace(/1+/g, (run, x) => {
                                    const w = run.length * get.dot;
                                    d += `M${x * get.dot} ${y * get.dot}h${w}v${get.dot}h-${w}z`;
                                    return run;
                                }));
                                return d || "M0 0";
                            }
                        }
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Txt {
                    Layout.fillWidth: true
                    text: Translation.tr("Get the app")
                    font.pixelSize: 18
                    font.weight: Font.Bold
                    wrapMode: Text.WordWrap
                }
                Hint { Layout.fillWidth: true; text: Translation.tr("Scan this on the same Wi-Fi and install it. It works with this computer only.") }
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Only on your home Wi-Fi or your phone's hotspot, never on public Wi-Fi.")
                    color: Appearance.colors.colError
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    component Feature: Glass {
        id: feature
        property string icon
        property string title
        property string line: ""
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 62
        radius: 2
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 14
            spacing: 13
            MaterialSymbol { text: feature.icon; iconSize: 24; color: root.accent }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Txt { Layout.fillWidth: true; text: feature.title; font.weight: Font.DemiBold; elide: Text.ElideRight }
                Hint { visible: feature.line !== ""; Layout.fillWidth: true; text: feature.line; elide: Text.ElideRight; wrapMode: Text.NoWrap; font.pixelSize: Appearance.font.pixelSize.small }
            }
        }
    }

    // A stop on the way of an update, joined to the next by a line.
    component Stop: Item {
        id: stop
        property string icon
        property string title
        property string line
        property bool end: false
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.maximumHeight: 112
        implicitHeight: 96
        Rectangle {
            visible: !stop.end
            x: 28
            anchors { top: parent.verticalCenter; bottom: parent.bottom; bottomMargin: -(parent.height / 2 + 12) }
            width: 3
            color: Qt.alpha(root.accent, 0.55)
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 59
            height: 59
            radius: 2
            color: stop.end ? root.accent : Appearance.m3colors.m3primaryContainer
            MaterialSymbol {
                anchors.centerIn: parent
                text: stop.icon
                iconSize: 28
                color: stop.end ? root.onAccent : Appearance.m3colors.m3onPrimaryContainer
            }
        }
        Glass {
            anchors { fill: parent; leftMargin: 82 }
            ColumnLayout {
                anchors { fill: parent; leftMargin: 20; rightMargin: 20; topMargin: 8; bottomMargin: 8 }
                spacing: 3
                Item { Layout.fillHeight: true }
                Txt { Layout.fillWidth: true; text: stop.title; font.pixelSize: 19; font.weight: Font.Bold; elide: Text.ElideRight }
                Hint { Layout.fillWidth: true; text: stop.line }
                Item { Layout.fillHeight: true }
            }
        }
    }

    // A small terminal with commands; a click copies one.
    component Commands: Glass {
        id: term
        property var commands: []
        property int copied: -1
        Layout.fillWidth: true
        implicitHeight: termColumn.implicitHeight + 24
        color: Qt.alpha(root.paper, 0.86)
        Timer { id: copiedTimer; interval: 1600; onTriggered: term.copied = -1 }

        Column {
            id: termColumn
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            Repeater {
                model: term.commands
                Rectangle {
                    id: cmd
                    required property var modelData
                    required property int index
                    width: termColumn.width
                    height: 38
                    radius: 2
                    color: cmdArea.containsMouse || activeFocus ? root.glassLit : "transparent"
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.run + ". " + modelData.what
                    function copy(): void {
                        root.run(["wl-copy", "--", modelData.run]);
                        term.copied = index;
                        copiedTimer.restart();
                    }
                    Keys.onSpacePressed: copy()
                    RowLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                        spacing: 10
                        StyledText { text: "$"; color: root.accent; font.family: Appearance.font.family.monospace; font.weight: Font.Bold }
                        Txt { text: cmd.modelData.run; font.family: Appearance.font.family.monospace; font.weight: Font.DemiBold }
                        Hint {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignRight
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            text: term.copied === cmd.index ? Translation.tr("Copied") : cmd.modelData.what
                            color: term.copied === cmd.index ? root.accent : root.dim
                        }
                        MaterialSymbol {
                            text: term.copied === cmd.index ? "check" : "content_copy"
                            iconSize: 17
                            color: cmdArea.containsMouse || term.copied === cmd.index ? root.accent : root.dim
                        }
                    }
                    MouseArea {
                        id: cmdArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cmd.copy()
                    }
                }
            }
        }
    }

    // ---- The window -------------------------------------------------------

    FloatingWindow {
        id: win
        // Not translated: the window rule matches this exact string.
        title: "Welcome to Toren"
        color: root.paper

        // The rule floats this at 1140x720; a small screen gets what fits.
        readonly property int fitW: win.screen ? Math.min(1140, win.screen.width - 24) : 1140
        readonly property int fitH: win.screen ? Math.min(720, win.screen.height - 56) : 720
        readonly property bool cramped: fitW < 1140 || fitH < 720
        implicitWidth: fitW
        implicitHeight: fitH
        minimumSize: Qt.size(Math.min(980, fitW), Math.min(640, fitH))
        maximumSize: cramped ? Qt.size(fitW, fitH) : Qt.size(16777215, 16777215)
        onClosed: Qt.quit()

        Shortcut { sequences: ["Right", "Return", "Enter"]; onActivated: root.next() }
        Shortcut { sequence: "Left"; onActivated: root.back() }
        Shortcut { sequence: "Escape"; onActivated: Qt.quit() }

        HoverHandler {
            id: look
            onPointChanged: {
                root.lookX = Math.max(-1, Math.min(1, point.position.x / win.width * 2 - 1));
                root.lookY = Math.max(-1, Math.min(1, point.position.y / win.height * 2 - 1));
            }
            onHoveredChanged: if (!hovered) { root.lookX = 0; root.lookY = 0; }
        }

        // The wallpaper: sharp on the first and last step, out of focus behind
        // the others, and a little further along with every one.
        Item {
            anchors.fill: parent
            clip: true
            Image {
                id: back
                width: parent.width * 1.14
                height: parent.height * 1.06
                source: root.wallpaper
                sourceSize.width: 1600
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: false
            }
            MultiEffect {
                source: back
                width: back.width
                height: back.height
                y: -parent.height * 0.03
                x: -parent.width * (0.02 + 0.10 * root.step / (root.count - 1))
                transform: Translate { x: -root.lookX * 14; y: -root.lookY * 12 }
                autoPaddingEnabled: false
                blurEnabled: true
                blurMax: 48
                blur: root.first || root.last ? 0 : 1
                saturation: root.first || root.last ? 0 : 0.15
                Behavior on x { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
                Behavior on blur { NumberAnimation { duration: 480 } }
            }
            Rectangle {
                anchors.fill: parent
                color: root.paper
                opacity: root.first || root.last ? 0.38 : 0.66
                Behavior on opacity { NumberAnimation { duration: 480 } }
            }
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(root.paper, 0.75) }
                    GradientStop { position: 0.65; color: Qt.alpha(root.paper, 0) }
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 32
            anchors.topMargin: 24
            anchors.bottomMargin: 26
            spacing: 22

            // Where you are
            Row {
                id: progress
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: root.count
                    Item {
                        id: segment
                        required property int index
                        width: (progress.width - (root.count - 1) * progress.spacing) / root.count
                        height: 16
                        Accessible.role: Accessible.PageTab
                        Accessible.name: String(index + 1)
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: segmentArea.containsMouse ? 8 : 5
                            radius: height / 2
                            color: Qt.alpha(root.ink, 0.22)
                            Behavior on height { NumberAnimation { duration: 120 } }
                            Rectangle {
                                width: segment.index <= root.step ? parent.width : 0
                                height: parent.height
                                radius: parent.radius
                                color: root.accent
                                Behavior on width { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                            }
                        }
                        MouseArea {
                            id: segmentArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.step = segment.index
                        }
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Hero {
                    index: 0
                    title: Translation.tr("Welcome to Toren")
                    line: Translation.tr("It's all yours now. Take a minute to make it feel that way.")
                    PillButton {
                        big: true
                        primary: true
                        text: Translation.tr("Let's go")
                        icon: "arrow_forward"
                        onClicked: root.next()
                    }
                }

                Page {
                    index: 1
                    title: Translation.tr("Make it yours")
                    line: Translation.tr("Pick a wallpaper and every colour follows. Changes show right away.")
                    side: [
                        Choice {
                            value: Appearance.m3colors.darkmode
                            options: [
                                { label: Translation.tr("Light"), icon: "light_mode", value: false },
                                { label: Translation.tr("Dark"), icon: "dark_mode", value: true }
                            ]
                            onChosen: dark => root.run([Directories.wallpaperSwitchScriptPath, "--mode", dark ? "dark" : "light", "--noswitch"])
                        },
                        Choice {
                            value: (Config.options.bar.bottom ? 1 : 0) | (Config.options.bar.vertical ? 2 : 0)
                            options: [
                                { label: Translation.tr("Top"), icon: "arrow_upward", value: 0 },
                                { label: Translation.tr("Bottom"), icon: "arrow_downward", value: 1 },
                                { label: Translation.tr("Left"), icon: "arrow_back", value: 2 },
                                { label: Translation.tr("Right"), icon: "arrow_forward", value: 3 }
                            ]
                            onChosen: edge => {
                                Config.options.bar.bottom = (edge & 1) !== 0;
                                Config.options.bar.vertical = (edge & 2) !== 0;
                            }
                        },
                        Choice {
                            value: Config.options.bar.cornerStyle
                            options: [
                                { label: Translation.tr("Curved"), icon: "line_curve", value: 0 },
                                { label: Translation.tr("Floating"), icon: "page_header", value: 1 },
                                { label: Translation.tr("Straight"), icon: "toolbar", value: 2 }
                            ]
                            onChosen: style => Config.options.bar.cornerStyle = style
                        }
                    ]
                    MiniDesktop { Layout.fillWidth: true; Layout.fillHeight: true }
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 10
                        PillButton { text: Translation.tr("Choose wallpaper"); icon: "image"; onClicked: root.run(["toren-wallpaper", "wallpaper", "ui"]) }
                        PillButton { text: Translation.tr("Surprise me"); icon: "shuffle"; onClicked: root.run(["toren-wallpaper", "wallpaper", "random"]) }
                    }
                }

                Page {
                    index: 2
                    title: Translation.tr("Ready to work. Or play.")
                    line: Translation.tr("These apps are here already. Click one to open it.")
                    side: [
                        Hint { Layout.fillWidth: true; text: Translation.tr("Writing code? Neovim, Docker, Podman and Mise are installed too.") },
                        PillButton { text: Translation.tr("Sign in to GitHub"); icon: "login"; onClicked: root.run(["toren-app", "terminal", "--", "gh", "auth", "login"]) }
                    ]
                    Item { Layout.fillHeight: true }
                    GridLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        columns: 3
                        columnSpacing: 12
                        rowSpacing: 12
                        Tile { icon: "travel_explore"; appIcon: "brave-browser"; title: "Brave"; line: Translation.tr("The web, with ads blocked"); command: ["toren-app", "browser"] }
                        Tile { icon: "folder_open"; appIcon: "system-file-manager"; title: "Files"; line: Translation.tr("Everything in its place"); command: ["toren-app", "files"] }
                        Tile { icon: "image"; appIcon: "org.toren.viewer"; title: "Viewer"; line: Translation.tr("Pictures, videos, music, documents"); command: ["toren-viewer"] }
                        Tile { icon: "storefront"; appIcon: "toren-store"; title: "Store"; line: Translation.tr("Get more apps"); command: ["toren-store"] }
                        Tile { icon: "terminal"; appIcon: "com.mitchellh.ghostty"; title: "Ghostty"; line: Translation.tr("A very fast terminal"); command: ["toren-app", "terminal"] }
                        Tile { icon: "tune"; appIcon: "preferences-desktop-default-applications"; title: Translation.tr("Default apps"); line: Translation.tr("Choose what opens what"); command: ["toren-shell", "hub", "open", "default-apps"] }
                    }
                    Item { Layout.fillHeight: true }
                }

                Page {
                    index: 3
                    title: Translation.tr("Fly without the mouse")
                    line: Translation.tr("Super is the key with the Windows logo. Hold it, and the desktop listens.")
                    side: [
                        PillButton { text: Translation.tr("See or change them all"); icon: "keyboard"; onClicked: root.settings("keybinds") }
                    ]
                    Item { Layout.fillHeight: true }
                    // session/welcome_test.sh checks these against binds.lua.
                    GridLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        columns: 2
                        columnSpacing: 12
                        rowSpacing: 12
                        Combo { keys: ["Super", "Space"]; title: Translation.tr("Find anything") }
                        Combo { keys: ["Super", "Return"]; title: Translation.tr("Terminal") }
                        Combo { keys: ["Super", "E"]; title: Translation.tr("Files") }
                        Combo { keys: ["Super", "B"]; title: Translation.tr("Browser") }
                        Combo { keys: ["Super", "Tab"]; title: Translation.tr("All workspaces") }
                        Combo { keys: ["Super", "Q"]; title: Translation.tr("Close window") }
                        Combo { keys: ["Super", "Escape"]; title: Translation.tr("Quick settings") }
                        Combo { keys: ["Super", "comma"]; title: Translation.tr("Settings") }
                        Combo { keys: ["Super", "Shift", "S"]; title: Translation.tr("Screenshot") }
                        Combo { keys: ["Super", "L"]; title: Translation.tr("Lock") }
                    }
                    Item { Layout.fillHeight: true }
                }

                Page {
                    index: 4
                    title: Translation.tr("Your phone, right here")
                    line: Translation.tr("Toren Connect links your Android phone over Wi-Fi or Bluetooth. Nothing goes through the internet.")
                    side: [
                        GetApp { id: getApp },
                        PillButton {
                            text: getApp.here ? Translation.tr("Phone settings") : Translation.tr("Connect to phones")
                            icon: getApp.here ? "settings" : "link"
                            primary: !getApp.here
                            // The same switch as in Settings, which opens when it is not enough.
                            onClicked: getApp.here ? root.settings("phone") : turnOn.running = true
                            Process {
                                id: turnOn
                                command: ["sh", "-c", "s=${XDG_CONFIG_HOME:-$HOME/.config}/service/toren-connect; command -v toren-connect >/dev/null && [ -d \"$s\" ] && rm -f \"$s/down\" && sv up \"$s\" >/dev/null && ! toren firewall --json 2>/dev/null | jq -e '.on and (any(.services[]; .id == \"kdeconnect\" and .on) | not)' >/dev/null"]
                                onExited: code => { if (code !== 0) root.settings("phone"); }
                            }
                        }
                    ]
                    PhoneScene { Layout.fillWidth: true; Layout.fillHeight: true }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 12
                        rowSpacing: 12
                        Feature { icon: "swap_horiz"; title: Translation.tr("Files, both ways"); line: Translation.tr("Photos, documents, links") }
                        Feature { icon: "forum"; title: Translation.tr("Answer messages"); line: Translation.tr("Straight from the PC") }
                        Feature { icon: "music_note"; title: Translation.tr("Control music"); line: Translation.tr("On the phone or the PC") }
                        Feature { icon: "ring_volume"; title: Translation.tr("Find your phone"); line: Translation.tr("It rings, even on silent") }
                    }
                }

                Page {
                    index: 5
                    title: Translation.tr("Go back in time")
                    line: Translation.tr("Update without worry. If something breaks, yesterday is one restart away.")
                    side: [
                        PillButton { text: Translation.tr("Open Updates"); icon: "system_update_alt"; onClicked: root.settings("updates") },
                        Hint { Layout.fillWidth: true; text: Translation.tr("Or use the terminal (Super + Enter). Click a command to copy it.") }
                    ]
                    Item { Layout.fillHeight: true }
                    // session/welcome_test.sh checks these against the manual.
                    Commands {
                        Layout.bottomMargin: 4
                        commands: [
                            { run: "toren update --check", what: Translation.tr("Is there anything new?") },
                            { run: "sudo toren update", what: Translation.tr("Update everything") },
                            { run: "toren snapshot", what: Translation.tr("List the snapshots") },
                            { run: "sudo toren rollback --system NAME", what: Translation.tr("Go back to one") }
                        ]
                    }
                    Stop { icon: "photo_camera"; title: Translation.tr("A snapshot is taken"); line: Translation.tr("Toren keeps the system as it was (on Btrfs, the usual choice).") }
                    Stop { icon: "system_update_alt"; title: Translation.tr("The update is installed"); line: Translation.tr("When you say so. Your own files are not touched.") }
                    Stop { end: true; icon: "history"; title: Translation.tr("Not happy? Go back"); line: Translation.tr("Restart and pick “Toren Linux snapshots” in the boot menu.") }
                    Item { Layout.fillHeight: true }
                }

                Hero {
                    index: 6
                    title: Translation.tr("You're all set")
                    line: Translation.tr("Go and make something great.")
                    maskSize: 0.68
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        Tile { icon: "tune"; appIcon: "preferences-system"; title: Translation.tr("Settings"); line: Translation.tr("Change anything"); command: ["toren-shell", "hub", "open"] }
                        Tile { icon: "storefront"; appIcon: "toren-store"; title: Translation.tr("Store"); line: Translation.tr("Get more apps"); command: ["toren-store"] }
                        Tile { icon: "smartphone"; title: Translation.tr("Phone"); line: Translation.tr("Pair it with a code"); command: ["toren-shell", "hub", "open", "phone"] }
                    }
                    RowLayout {
                        spacing: 6
                        Repeater {
                            id: reopen
                            readonly property var keys: ["Super", "F1"]
                            model: keys
                            Key { required property string modelData; label: modelData }
                        }
                        Txt { Layout.leftMargin: 8; text: Translation.tr("opens this tour again") }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                PillButton { visible: !root.last; text: Translation.tr("Skip"); onClicked: Qt.quit() }
                Item { Layout.fillWidth: true }
                PillButton { visible: !root.first; text: Translation.tr("Back"); icon: "arrow_back"; onClicked: root.back() }
                PillButton {
                    visible: !root.first
                    primary: true
                    text: root.last ? Translation.tr("Finish") : Translation.tr("Next")
                    icon: root.last ? "check" : "arrow_forward"
                    onClicked: root.next()
                }
            }
        }
    }
}
