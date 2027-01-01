import qs.modules.common
import qs.modules.common.widgets
import QtQuick

// One resource readout, as on the lying bar (bar/Resource.qml) but stacked: the
// label, the percentage, and a thin usage bar that turns the error colour past
// the warning threshold.
Column {
    id: root
    required property string label
    required property double percentage
    property int warningThreshold: 100
    readonly property bool warning: percentage * 100 >= warningThreshold
    spacing: 1

    StyledText {
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.label
        color: Appearance.colors.colOnLayer1Inactive
        font.pixelSize: 9
        font.weight: Font.DemiBold
        font.letterSpacing: 0.4
    }
    StyledText {
        anchors.horizontalCenter: parent.horizontalCenter
        text: `${Math.round(root.percentage * 100)}%`
        color: root.warning ? Appearance.colors.colError : Appearance.colors.colOnLayer1
        font.pixelSize: Appearance.font.pixelSize.smallest
        font.family: Appearance.font.family.monospace
    }
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 24
        height: 2
        color: Appearance.colors.colLayer1Hover
        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, root.percentage))
            height: parent.height
            color: root.warning ? Appearance.colors.colError : Appearance.colors.colPrimary
        }
    }
}
