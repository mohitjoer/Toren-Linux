import QtQuick
import QtQuick.Effects
import qs.Ui
import qs.Ui.Singletons
import "lib/store.js" as StoreLogic

// One featured product as a coloured panel: its art when it ships any, else its
// icon's own colours washed across the panel, else the accent.
Rectangle {
    id: panel

    property var item: null
    property bool compact: false        // a side tile: no button, smaller type
    property string busyKey: ""
    property string installStage: ""
    property bool reducedMotion: false

    signal opened()
    signal installRequested()

    readonly property bool busy: busyKey !== "" && busyKey === StoreLogic.itemKey(item)
    readonly property string action: StoreLogic.primaryAction(item)
    readonly property bool actionable: ["INSTALL", "UPDATE", "APPLY"].indexOf(action) >= 0
    readonly property int pad: compact ? Tokens.s4 : Tokens.s6

    radius: Tokens.radiusCard
    color: Qt.tint(Tokens.paperLift, Tokens.tint10)
    clip: true
    activeFocusOnTab: visible && enabled
    Accessible.role: Accessible.Button
    Accessible.name: StoreLogic.displayName(item)
    Accessible.description: String(item && item.summary || "")
    Accessible.onPressAction: panel.opened()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            panel.opened();
            event.accepted = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        visible: !cover.hasArtwork && !cover.iconReady
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.rgba(Tokens.sun.r, Tokens.sun.g, Tokens.sun.b, 0.1) }
            GradientStop { position: 1; color: Qt.rgba(Tokens.sun.r, Tokens.sun.g, Tokens.sun.b, 0.42) }
        }
    }
    Image {
        id: washSource
        anchors.fill: parent
        visible: false
        source: cover.appIcon
        sourceSize: Qt.size(128, 128)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    // Clipping is square, so the picture is masked to the panel's round corners.
    Rectangle {
        id: corners
        anchors.fill: parent
        radius: panel.radius
        visible: false
        layer.enabled: true
    }
    Item {
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: corners }
        MultiEffect {
            anchors.fill: parent
            visible: !cover.hasArtwork && cover.iconReady
            source: washSource
            scale: 1.7
            blurEnabled: true
            blur: 1
            blurMax: 64
            blurMultiplier: 2
            opacity: 0.6
        }
        ProductMedia {
            anchors.fill: parent
            visible: cover.hasArtwork
            source: cover.coverArt
            mode: "hero"
            surface: Tokens.paperLift
        }
    }
    // Keeps the text readable whatever colour is behind it.
    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.rgba(Tokens.paper.r, Tokens.paper.g, Tokens.paper.b, 0.82) }
            GradientStop { position: 0.55; color: Qt.rgba(Tokens.paper.r, Tokens.paper.g, Tokens.paper.b, 0.6) }
            GradientStop { position: 1; color: Qt.rgba(Tokens.paper.r, Tokens.paper.g, Tokens.paper.b, 0.1) }
        }
    }

    ProductCover {
        id: cover
        anchors { right: parent.right; rightMargin: panel.compact ? Tokens.s4 : Tokens.s7; verticalCenter: parent.verticalCenter }
        width: panel.compact ? 64 : 148
        height: width
        plain: true
        visible: !hasArtwork
        item: panel.item
    }

    Column {
        id: story
        anchors {
            left: parent.left; leftMargin: panel.pad
            right: cover.left; rightMargin: Tokens.s4
            verticalCenter: parent.verticalCenter
        }
        spacing: Tokens.s2

        Text {
            width: parent.width
            text: I18n.tr(StoreLogic.sourceLabel(panel.item))
            color: Tokens.inkDim
            font.family: Tokens.ui
            font.pixelSize: Tokens.fMicro
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: StoreLogic.displayName(panel.item)
            textFormat: Text.PlainText
            color: Tokens.ink
            font.family: Tokens.display
            font.pixelSize: panel.compact ? 18 : Tokens.fHero
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: String(panel.item && (panel.item.summary || panel.item.description) || "")
            textFormat: Text.PlainText
            color: Tokens.inkDim
            font.family: Tokens.ui
            font.pixelSize: panel.compact ? Tokens.fMicro : Tokens.fRow
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Item { width: 1; height: Tokens.s2; visible: buttons.visible }
        Row {
            id: buttons
            visible: !panel.compact
            spacing: Tokens.s2
            Btn {
                visible: panel.actionable || panel.busy
                primary: true
                text: I18n.tr(panel.busy ? panel.installStage : panel.action)
                armed: panel.busyKey === ""
                onAct: panel.installRequested()
                Accessible.role: Accessible.Button
                Accessible.name: text
                Accessible.onPressAction: if (armed) panel.installRequested()
            }
            Btn {
                text: I18n.tr("SEE DETAILS")
                onAct: panel.opened()
                Accessible.role: Accessible.Button
                Accessible.name: text
                Accessible.onPressAction: panel.opened()
            }
        }
    }

    ProgressLine {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: panel.busy
        stage: panel.installStage
        reducedMotion: panel.reducedMotion
    }
    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: hover.hovered && panel.compact ? Tokens.tint5 : "transparent"
        border.width: Tokens.border
        border.color: panel.activeFocus ? Tokens.bone : (hover.hovered ? Tokens.line : Tokens.lineSoft)
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        property bool onButton: false
        onPressedChanged: if (pressed)
            onButton = buttons.visible && buttons.contains(buttons.mapFromItem(panel, point.position))
        onTapped: if (!onButton) panel.opened()
    }
}
