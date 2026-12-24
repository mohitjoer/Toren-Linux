import QtQuick
import qs.Ui.Singletons

// One named look: its wallpaper, its name and how it colours the desktop. The
// whole card applies it; the look in use carries the accent edge and a tick.
Rectangle {
    id: card

    property var look: ({})
    property bool current: false
    property bool busy: false
    signal apply()
    signal remove()

    readonly property bool dark: look.mode !== "light"
    readonly property bool raised: hover.hovered || activeFocus

    // What the Material scheme does, in words. An unknown one shows its own name.
    function schemeName(s) {
        switch (s) {
        case "scheme-monochrome": return I18n.tr("Black and white");
        case "scheme-neutral": return I18n.tr("Muted");
        case "scheme-tonal-spot": return I18n.tr("Soft");
        case "scheme-content": return I18n.tr("Natural");
        case "scheme-fidelity": return I18n.tr("Vivid");
        case "scheme-fruit-salad": return I18n.tr("Playful");
        default: return String(s || "").replace(/^scheme-/, "").replace(/-/g, " ");
        }
    }

    function activate() { if (!current && !busy) apply() }

    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: title.text
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            activate();
            event.accepted = true;
        }
    }

    implicitHeight: picture.height + caption.height
    radius: Tokens.radiusCard
    color: raised ? Tokens.tint10 : Tokens.tint5
    Behavior on color { ColorAnimation { duration: Tokens.snap } }

    HoverHandler { id: hover; cursorShape: card.current ? Qt.ArrowCursor : Qt.PointingHandCursor }
    TapHandler { onTapped: card.activate() }

    Item {
        id: picture
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Math.round(width * 9 / 16)
        clip: true

        Rectangle { anchors.fill: parent; color: Tokens.tint10 }
        Image {
            anchors.fill: parent
            source: card.look.wallpaperPath ? "file://" + encodeURI(card.look.wallpaperPath).replace(/#/g, "%23").replace(/\?/g, "%3F") : ""
            // decoded at card size, off the main thread: the originals run to 11 MB
            sourceSize.width: 560
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            opacity: status === Image.Ready ? 1 : 0
            scale: card.raised && !card.current ? 1.04 : 1
            Behavior on opacity { NumberAnimation { duration: Tokens.swap } }
            Behavior on scale { NumberAnimation { duration: Tokens.swap; easing.type: Tokens.ease } }
        }

        Rectangle { // state: in use, being applied, or what a click does
            anchors { right: parent.right; top: parent.top; margins: Tokens.s2 }
            visible: opacity > 0
            opacity: card.current || card.busy || card.raised ? 1 : 0
            width: state.implicitWidth + Tokens.s3 * 2
            height: Tokens.px(24)
            radius: Tokens.radius
            color: Tokens.sun
            Behavior on opacity { NumberAnimation { duration: Tokens.snap } }
            Text {
                id: state
                anchors.centerIn: parent
                text: card.busy ? I18n.tr("Applying…") : (card.current ? "✓ " + I18n.tr("Active") : I18n.tr("Apply"))
                color: Tokens.inkOnSun
                font.family: Tokens.ui
                font.pixelSize: Tokens.fMicro
                font.weight: Font.DemiBold
            }
        }
    }

    Item {
        id: caption
        anchors { left: parent.left; right: parent.right; top: picture.bottom }
        height: Tokens.px(56)

        Column {
            anchors {
                left: parent.left; leftMargin: Tokens.s3
                right: extras.left; rightMargin: Tokens.s2
                verticalCenter: parent.verticalCenter
            }
            spacing: 2
            Text {
                id: title
                width: parent.width
                text: card.look.title || card.look.name || ""
                color: Tokens.ink
                elide: Text.ElideRight
                font.family: Tokens.ui
                font.pixelSize: Tokens.fRow
                font.weight: Font.DemiBold
            }
            Text {
                width: parent.width
                text: (card.dark ? I18n.tr("Dark") : I18n.tr("Light")) + (card.look.scheme ? " · " + card.schemeName(card.look.scheme) : "")
                color: Tokens.inkMuted
                elide: Text.ElideRight
                font.family: Tokens.ui
                font.pixelSize: Tokens.fMicro
            }
        }

        Row {
            id: extras
            anchors { right: parent.right; rightMargin: Tokens.s3; verticalCenter: parent.verticalCenter }
            spacing: Tokens.s2
            Rectangle { // the accent it fixes, when it does not take one from the picture
                visible: !!card.look.accent
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.px(14); height: width; radius: width / 2
                color: card.look.accent || "transparent"
                border.width: 1
                border.color: Tokens.line
            }
            Text { // one the user added can be taken out again
                visible: card.look.yours === true
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.tr("Remove")
                color: removeHover.hovered ? Tokens.err : Tokens.inkMuted
                font.family: Tokens.ui
                font.pixelSize: Tokens.fMicro
                HoverHandler { id: removeHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: card.remove() }
            }
        }
    }

    Rectangle { // edge
        anchors.fill: parent
        color: "transparent"
        radius: card.radius
        border.width: card.current || card.activeFocus ? 2 : 1
        border.color: card.current || card.activeFocus ? Tokens.sun : (card.raised ? Tokens.lineStrong : Tokens.lineSoft)
        Behavior on border.color { ColorAnimation { duration: Tokens.snap } }
    }
}
