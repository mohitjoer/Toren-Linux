pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// The bar's colour carried around the other three edges of the screen, so the
// bar and the screen's rim read as one frame. Each strip reserves its own space,
// and the compositor lays one beside the other. With rounded corners on, a curved piece fills each inner corner
// of the frame, and a thin line follows its inside edge. A bar that hides itself leaves its edge to the fourth strip.
Scope {
    id: root

    readonly property int curve: 18 // radius of the inner corners

    component Strip: PanelWindow {
        id: strip
        required property string edge
        visible: !GlobalStates.screenLocked
        anchors {
            left: strip.edge !== "right"
            right: strip.edge !== "left"
            top: strip.edge !== "bottom"
            bottom: strip.edge !== "top"
        }
        implicitWidth: Config.options.bar.frameWidth
        implicitHeight: Config.options.bar.frameWidth
        exclusiveZone: Config.options.bar.frameWidth
        mask: Region {}
        color: Appearance.barColor
        WlrLayershell.namespace: "quickshell:screenFrame"
    }

    // Reserves nothing itself, so it is laid out inside the strips and the bar.
    component Inner: PanelWindow {
        id: inner
        required property bool atTop
        required property bool atLeft
        visible: !GlobalStates.screenLocked
        anchors { top: inner.atTop; bottom: !inner.atTop; left: inner.atLeft; right: !inner.atLeft }
        implicitWidth: piece.implicitSize
        implicitHeight: piece.implicitSize
        exclusiveZone: 0
        mask: Region {}
        color: "transparent"
        WlrLayershell.namespace: "quickshell:screenFrame"
        RoundCorner {
            id: piece
            anchors.fill: parent
            implicitSize: root.curve
            color: Appearance.barColor
            corner: inner.atTop ? (inner.atLeft ? RoundCorner.CornerEnum.TopLeft : RoundCorner.CornerEnum.TopRight)
                : (inner.atLeft ? RoundCorner.CornerEnum.BottomLeft : RoundCorner.CornerEnum.BottomRight)
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: 1
                strokeColor: Appearance.frameLineColor
                fillColor: "transparent"
                PathAngleArc {
                    centerX: inner.atLeft ? root.curve : 0
                    centerY: inner.atTop ? root.curve : 0
                    radiusX: root.curve - 0.5
                    radiusY: root.curve - 0.5
                    startAngle: inner.atTop ? (inner.atLeft ? 180 : 270) : (inner.atLeft ? 90 : 0)
                    sweepAngle: 90
                }
            }
        }
    }

    // The straight part of the line, between two curves.
    component Line: PanelWindow {
        id: line
        required property string edge
        readonly property bool upright: edge === "left" || edge === "right"
        readonly property int inset: Appearance.square ? 0 : root.curve
        visible: !GlobalStates.screenLocked
        anchors {
            left: line.edge !== "right"
            right: line.edge !== "left"
            top: line.edge !== "bottom"
            bottom: line.edge !== "top"
        }
        margins {
            left: line.upright ? 0 : line.inset
            right: line.upright ? 0 : line.inset
            top: line.upright ? line.inset : 0
            bottom: line.upright ? line.inset : 0
        }
        implicitWidth: 4
        implicitHeight: 4
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: 0
        mask: Region {}
        color: "transparent"
        WlrLayershell.namespace: "quickshell:screenFrame"
        Rectangle {
            x: line.edge === "right" ? parent.width - 1 : 0
            y: line.edge === "bottom" ? parent.height - 1 : 0
            width: line.upright ? 1 : parent.width
            height: line.upright ? parent.height : 1
            color: Appearance.frameLineColor
        }
    }

    Variants {
        model: Quickshell.screens
        Scope {
            id: one
            required property ShellScreen modelData
            readonly property bool hasBar: GlobalStates.barOpen && Config.options.bar.showBackground && !Config.options.bar.autoHide.enable
                && DisplayPrefs.showsBar(one.modelData.name)
                && (Config.options.bar.screenList.length === 0 || Config.options.bar.screenList.includes(one.modelData.name))
            readonly property string barEdge: !one.hasBar ? "" : Config.options.bar.vertical
                ? (Config.options.bar.bottom ? "right" : "left")
                : (Config.options.bar.bottom ? "bottom" : "top")
            Variants {
                model: ["top", "bottom", "left", "right"].filter(e => e !== one.barEdge)
                Strip {
                    required property string modelData
                    edge: modelData
                    screen: one.modelData
                }
            }
            Variants {
                model: Appearance.square ? [] : ["top left", "top right", "bottom left", "bottom right"]
                Inner {
                    required property string modelData
                    atTop: modelData.startsWith("top")
                    atLeft: modelData.endsWith("left")
                    screen: one.modelData
                }
            }
            Variants {
                model: ["top", "bottom", "left", "right"]
                Line {
                    required property string modelData
                    edge: modelData
                    screen: one.modelData
                }
            }
        }
    }
}
