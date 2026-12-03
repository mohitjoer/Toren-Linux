import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

RippleButton {
    id: button

    property string buttonIcon
    property string buttonText
    property bool keyboardDown: false
    property real size: 112

    buttonRadius: 0
    colBackground: button.keyboardDown ? Appearance.colors.colPrimaryActive :
        button.focus ? Appearance.colors.colPrimary :
        Appearance.colors.colLayer1
    colBackgroundHover: button.focus ? Appearance.colors.colPrimaryHover : Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colPrimaryActive
    property color colText: (button.down || button.keyboardDown || button.focus) ?
        Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0

    Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
    background.implicitHeight: size
    background.implicitWidth: size
    background.border.width: 1
    background.border.color: button.focus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant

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
            iconSize: 36
            text: buttonIcon
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: button.size - 16
            color: button.colText
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            font.family: Appearance.font.family.main
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: button.focus ? Font.Medium : Font.Normal
            text: buttonText
        }
    }

    StyledToolTip {
        text: buttonText
    }

}
