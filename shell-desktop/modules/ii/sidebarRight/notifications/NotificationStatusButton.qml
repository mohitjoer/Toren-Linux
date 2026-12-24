import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

GroupButton {
    id: button
    property string buttonIcon: ""
    property string buttonText: ""

    baseHeight: 30
    baseWidth: content.implicitWidth + 24
    clickedWidth: baseWidth + 4

    bounce: false
    buttonRadius: Appearance.corner(2)
    buttonRadiusPressed: buttonRadius
    colBackground: "transparent"
    colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.92)
    colBackgroundActive: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.86)
    colBackgroundToggled: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.9)
    colBackgroundToggledHover: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.85)
    colBackgroundToggledActive: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.8)
    property color colText: toggled ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1

    Rectangle { // Edge
        anchors.fill: parent
        color: "transparent"
        radius: Appearance.corner(2)
        border.width: 1
        border.color: button.toggled || button.hovered ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.4) : ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.84)
    }

    contentItem: Item {
        id: content
        anchors.fill: parent
        implicitWidth: contentRowLayout.implicitWidth
        implicitHeight: contentRowLayout.implicitHeight
        RowLayout {
            id: contentRowLayout
            anchors.centerIn: parent
            spacing: 5
            MaterialSymbol {
                visible: buttonIcon !== ""
                text: buttonIcon
                iconSize: 18
                color: button.colText
            }
            StyledText {
                visible: buttonText !== ""
                text: buttonText
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: button.colText
            }
        }
    }

}