pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

Item {
    id: root
    property real padding: 4
    // As wide as the columns need, so no description is cut off; a screen too
    // small for that scrolls.
    implicitWidth: Math.min(flow.implicitWidth + Appearance.insets.small * 2, (QsWindow?.window?.screen.width ?? 0) * 0.92)
    implicitHeight: (QsWindow?.window?.screen.height ?? 0) * 0.78

    StyledFlickable {
        id: flickable
        clip: true
        anchors.fill: parent
        anchors.margins: Appearance.insets.small
        contentHeight: height
        contentWidth: flow.implicitWidth
        Flow {
            id: flow
            height: flickable.height
            flow: Flow.TopToBottom
            spacing: 10
            Repeater {
                model: HyprlandKeybinds.keybindCategories
                delegate: CheatsheetKeybindsCategory {
                    required property var modelData
                    categoryName: modelData
                }
            }
        }
    }

    ScrollEdgeFade {
        target: flickable
        vertical: false
        color: Appearance.colors.colLayer0Base
    }
}
