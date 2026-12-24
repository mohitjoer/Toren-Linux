import QtQuick
import qs.modules.common

/**
 * The four corner marks of whatever is chosen. The installer and the welcome
 * tour draw the same ones.
 */
Item {
    id: root
    property int arm: 8
    property int thickness: 2
    property color color: Appearance.colors.colPrimary
    anchors.fill: parent

    Repeater {
        model: 4
        Item {
            required property int index
            x: index % 2 ? root.width - width : 0
            y: index > 1 ? root.height - height : 0
            width: root.arm
            height: root.arm
            Rectangle {
                width: parent.width
                height: root.thickness
                y: parent.index > 1 ? parent.height - height : 0
                color: root.color
            }
            Rectangle {
                width: root.thickness
                height: parent.height
                x: parent.index % 2 ? parent.width - width : 0
                color: root.color
            }
        }
    }
}
