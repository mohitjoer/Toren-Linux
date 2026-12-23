import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Layouts

RippleButton {
    id: button

    property string buttonIcon
    property bool destructive: false
    property bool keyboardDown: false
    property real tileWidth: 112
    property real tileHeight: 116

    readonly property bool selected: button.activeFocus
    readonly property color accent: button.destructive ? Appearance.colors.colError : Appearance.colors.colPrimary
    readonly property color onAccent: button.destructive ? Appearance.colors.colOnError : Appearance.colors.colOnPrimary

    buttonRadius: Appearance.rounding.small
    colBackground: button.selected
        ? ColorUtils.transparentize(button.accent, button.keyboardDown ? 0.72 : 0.86)
        : ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.96)
    colBackgroundHover: button.selected
        ? ColorUtils.transparentize(button.accent, 0.82)
        : ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.92)
    colRipple: ColorUtils.transparentize(button.accent, 0.7)

    background.implicitWidth: tileWidth
    background.implicitHeight: tileHeight

    // The pointer selects a tile only once it really moves. A menu that opens
    // under a resting pointer must not put Enter on, say, Shutdown.
    HoverHandler {
        property point entry
        property bool tracking: false
        onHoveredChanged: tracking = false
        onPointChanged: {
            if (!hovered)
                return;
            const pos = point.scenePosition;
            if (!tracking) {
                entry = Qt.point(pos.x, pos.y);
                tracking = true;
            } else if (Math.abs(pos.x - entry.x) + Math.abs(pos.y - entry.y) > 3) {
                button.forceActiveFocus();
            }
        }
    }

    Rectangle { // Outline
        anchors.fill: parent
        radius: button.buttonRadius
        color: "transparent"
        border.width: 1
        border.color: button.selected
            ? ColorUtils.transparentize(button.accent, 0.35)
            : ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.93)
        Behavior on border.color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            event.accepted = true;
            if (event.isAutoRepeat)
                return;
            keyboardDown = true;
            button.clicked();
        }
    }
    Keys.onReleased: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            keyboardDown = false;
            event.accepted = true;
        }
    }

    contentItem: Item {
        ColumnLayout {
            anchors.centerIn: parent
            spacing: 12

            Rectangle { // Icon badge
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 48
                implicitHeight: 48
                radius: height / 2
                color: button.selected ? button.accent : ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.93)
                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    iconSize: 24
                    fill: button.selected ? 1 : 0
                    color: button.selected ? button.onAccent : Appearance.colors.colOnLayer0
                    text: button.buttonIcon
                }
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: button.tileWidth - 16
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                color: button.selected ? Appearance.colors.colOnLayer0 : Appearance.colors.colOnLayer1
                font.pixelSize: Appearance.font.pixelSize.smallie
                font.weight: Font.Medium
                text: button.buttonText
            }
        }
    }
}
