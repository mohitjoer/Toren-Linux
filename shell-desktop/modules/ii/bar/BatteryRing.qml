import QtQuick
import QtQuick.Shapes
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

// The battery as a ring: the arc is the charge, a bolt shows it is charging.
Item {
    id: root
    readonly property bool isCharging: Battery.isCharging
    readonly property real percentage: Math.max(0, Math.min(1, Battery.percentage))
    readonly property bool isLow: !isCharging && percentage <= (Config.options?.battery?.low ?? 20) / 100
    property color ink: Appearance.colors.colOnLayer0
    readonly property color levelColor: isCharging ? Appearance.colors.colPrimary : isLow ? Appearance.colors.colError : ink
    implicitWidth: 18
    implicitHeight: 18

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath { // track
            strokeWidth: 2.5
            strokeColor: ColorUtils.transparentize(root.levelColor, 0.78)
            fillColor: "transparent"
            PathAngleArc {
                centerX: 9; centerY: 9
                radiusX: 7.5; radiusY: 7.5
                startAngle: -90
                sweepAngle: 360
            }
        }
        ShapePath { // charge
            strokeWidth: 2.5
            strokeColor: root.levelColor
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: 9; centerY: 9
                radiusX: 7.5; radiusY: 7.5
                startAngle: -90
                sweepAngle: 360 * root.percentage
            }
        }
    }
    MaterialSymbol {
        anchors.centerIn: parent
        visible: root.isCharging
        text: "bolt"
        fill: 1
        iconSize: 11
        color: root.levelColor
    }
}
