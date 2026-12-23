import qs.modules.common
import qs.modules.common.functions
import qs.services
import QtQuick
import Quickshell.Services.Notifications

RippleButton {
    id: button
    property string buttonText
    property string urgency

    implicitHeight: 32
    leftPadding: 15
    rightPadding: 15
    buttonRadius: Appearance.rounding.small
    colBackground: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.92)
    colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.86)
    colRipple: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.78)

    contentItem: StyledText {
        horizontalAlignment: Text.AlignHCenter
        text: buttonText
        font.pixelSize: Appearance.font.pixelSize.smallie
        font.weight: Font.Medium
        color: Appearance.colors.colOnLayer0
    }
}