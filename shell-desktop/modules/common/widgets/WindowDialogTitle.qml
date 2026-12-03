import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

StyledText {
    text: "Dialog Title"
    color: Appearance.colors.colOnLayer0
    wrapMode: Text.Wrap
    font {
        family: Appearance.font.family.main
        pixelSize: Appearance.font.pixelSize.title
        weight: Font.Medium
        variableAxes: Appearance.font.variableAxes.main
    }
}
