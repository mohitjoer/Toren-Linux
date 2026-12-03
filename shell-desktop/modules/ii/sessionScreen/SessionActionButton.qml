import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

RippleButton {
    id: button

    property string buttonIcon
    property string buttonText
    property bool keyboardDown: false
    property real tileWidth: 116
    property real tileHeight: 100

    readonly property bool activeState: button.focus || button.hovered || button.down || button.keyboardDown

    buttonRadius: 0
    colBackground: button.keyboardDown
        ? Qt.rgba(Appearance.colors.colPrimary.r, Appearance.colors.colPrimary.g, Appearance.colors.colPrimary.b, 0.30)
        : button.focus
            ? Qt.rgba(Appearance.colors.colPrimary.r, Appearance.colors.colPrimary.g, Appearance.colors.colPrimary.b, 0.18)
            : Qt.rgba(1, 1, 1, 0.05)
    colBackgroundHover: Qt.rgba(Appearance.colors.colPrimary.r, Appearance.colors.colPrimary.g, Appearance.colors.colPrimary.b, 0.22)
    colRipple: Qt.rgba(Appearance.colors.colPrimary.r, Appearance.colors.colPrimary.g, Appearance.colors.colPrimary.b, 0.35)
    property color colText: activeState ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0

    Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
    background.implicitWidth: tileWidth
    background.implicitHeight: tileHeight

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: 1
        border.color: button.activeState
            ? Appearance.colors.colPrimary
            : Qt.rgba(1, 1, 1, 0.12)
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, button.activeState ? 0.08 : 0.04) }
            GradientStop { position: 0.5; color: "transparent" }
        }
    }

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            keyboardDown = true
            button.clicked()
            event.accepted = true;
        }
    }
    Keys.onReleased: (event) => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            keyboardDown = false
            event.accepted = true;
        }
    }

    contentItem: ColumnLayout {
        anchors.centerIn: parent
        spacing: 8
        MaterialSymbol {
            id: icon
            Layout.alignment: Qt.AlignHCenter
            color: button.colText
            horizontalAlignment: Text.AlignHCenter
            iconSize: 32
            text: buttonIcon
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: button.tileWidth - 16
            color: button.activeState ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            font.family: Appearance.font.family.main
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: button.activeState ? Font.Medium : Font.Normal
            text: buttonText
        }
    }

    StyledToolTip {
        text: buttonText
    }
}
