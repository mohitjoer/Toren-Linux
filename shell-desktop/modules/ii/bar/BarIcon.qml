import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

// One bare icon of the bar that does something when clicked.
MouseArea {
    id: root
    property string symbol: ""
    property string tip: ""
    property bool on: false
    property color tint: on ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
    Layout.alignment: Qt.AlignCenter
    implicitWidth: 28
    implicitHeight: 26
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    Accessible.role: Accessible.Button
    Accessible.name: tip

    Rectangle {
        anchors.fill: parent
        radius: Appearance.corner(4)
        color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, root.pressed ? 0.8 : root.containsMouse ? 0.88 : 1)
    }
    MaterialSymbol {
        anchors.centerIn: parent
        text: root.symbol
        iconSize: 16
        fill: 1
        color: root.tint
    }
    StyledToolTip {
        extraVisibleCondition: root.containsMouse && root.tip !== ""
        text: root.tip
    }
}
