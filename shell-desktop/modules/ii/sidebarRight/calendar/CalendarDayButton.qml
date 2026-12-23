import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Layouts

RippleButton {
    id: button
    property string day
    property int isToday
    property bool bold
    property bool isTodayColumn: false // the weekday label over today

    Layout.fillWidth: false
    Layout.fillHeight: false
    implicitWidth: 36
    implicitHeight: bold ? 24 : 36

    toggled: (isToday == 1)
    buttonRadius: height / 2
    colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.91)
    colRipple: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.82)
    // Labels are disabled buttons; they must not look faded out.
    opacity: 1
    
    contentItem: StyledText {
        anchors.fill: parent
        text: day
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: bold ? 11 : Appearance.font.pixelSize.smallie
        font.weight: bold || isToday == 1 ? Font.DemiBold : Font.Medium
        color: bold ? (isTodayColumn ? Appearance.colors.colPrimary : Appearance.colors.colSubtext) :
            (isToday == 1) ? Appearance.m3colors.m3onPrimary : 
            (isToday == 0) ? Appearance.colors.colOnLayer0 :
            ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.68)

        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
    }
}

