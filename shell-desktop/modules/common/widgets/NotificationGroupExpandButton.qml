import qs.services
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import QtQuick.Layouts

RippleButton { // Expand button
    id: root
    required property int count
    required property bool expanded
    property bool closeMode: false
    property real fontSize: Appearance?.font.pixelSize.small ?? 12
    property real iconSize: closeMode ? 14 : 16
    implicitHeight: 24
    implicitWidth: closeMode ? 24 : Math.max(contentItem.implicitWidth + 5 * 2, 30)
    Layout.alignment: Qt.AlignVCenter
    Layout.fillHeight: false

    buttonRadius: Appearance.rounding.full
    colBackground: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.93)
    colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.85)
    colRipple: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.78)

    contentItem: Item {
        anchors.centerIn: parent
        implicitWidth: contentRow.implicitWidth
        RowLayout {
            id: contentRow
            anchors.centerIn: parent
            spacing: 3
            StyledText {
                Layout.leftMargin: 4
                visible: !root.closeMode && root.count > 1
                text: root.count
                font.pixelSize: root.fontSize
            }
            MaterialSymbol {
                text: root.closeMode ? "close" : "keyboard_arrow_down"
                iconSize: root.iconSize
                color: Appearance.colors.colOnLayer2
                rotation: (!root.closeMode && expanded) ? 180 : 0
                Behavior on rotation {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
        }
    }
}
