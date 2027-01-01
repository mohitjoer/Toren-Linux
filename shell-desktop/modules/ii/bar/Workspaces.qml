pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.toren
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Widgets

// Toren: The bar's workspaces,
// showing only the workspaces that exist, the active one and those with
// windows, in order. The original widget drew a fixed row of slots
// (bar.workspaces.shown, 10) and marks the empty ones with dots; Hyprland
// itself keeps no empty workspace but the active one, so its list is exactly
// what to show. Each workspace is a small dot; the active one stretches into a
// slim accent bar. Hovering springs a dot open over a soft glow and nudges its
// neighbours. Left click switches, the wheel
// steps through workspaces, right click opens the overview (BarContent).
ButtonMouseArea {
    id: root

    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(root.QsWindow.window?.screen)
    readonly property int activeId: root.monitor?.activeWorkspace?.id ?? 1
    property bool vertical: Config.options.bar.vertical
    readonly property real barThickness: vertical ? Appearance.sizes.verticalBarWidth : Appearance.sizes.barHeight
    // BarContent pads its group with this (read but never defined before).
    property real widgetPadding: 4
    property real workspaceButtonWidth: 26
    // Position in the row of the dot under the pointer, -1 for none
    property int hoveredIndex: -1
    property real iconSize: workspaceButtonWidth * 0.69
    // "line" and "blocks" show each workspace's number instead of a dot
    readonly property string design: Appearance.barDesign
    readonly property bool numbered: design === "line" || design === "blocks"

    // Per-workspace layouts moved to the right side of BarContent.qml.

    // The workspaces on this monitor: every regular one Hyprland has with windows,
    // plus the active one (at most one empty workspace is shown).
    readonly property var shownIds: {
        const monitorId = root.monitor?.id;
        const withWindows = HyprlandData.workspaces
            .filter(ws => ws.id > 0 && (monitorId === undefined || ws.monitorID === monitorId) && ws.windows > 0)
            .map(ws => ws.id);

        let ids = [...withWindows];
        if (root.activeId > 0 && !ids.includes(root.activeId)) {
            ids.push(root.activeId);
        }
        return ids.sort((a, b) => a - b);
    }

    onShownIdsChanged: if (hoveredIndex >= shownIds.length) hoveredIndex = -1

    Layout.alignment: vertical ? Qt.AlignHCenter : Qt.AlignVCenter
    Layout.fillWidth: vertical
    Layout.fillHeight: !vertical
    implicitWidth: vertical ? barThickness : row.implicitWidth
    implicitHeight: vertical ? row.implicitHeight : barThickness

    // Clicks belong to each workspace's own MouseArea; this one takes the wheel.
    acceptedButtons: Qt.NoButton
    hoverEnabled: true
    onWheel: event => {
        if (event.angleDelta.y < 0)
            HyprDispatch.run("workspace r+1");
        else if (event.angleDelta.y > 0)
            HyprDispatch.run("workspace r-1");
    }

    GridLayout {
        id: row
        anchors.centerIn: parent
        flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
        rowSpacing: 0
        columnSpacing: 0

        // Toren Logo Button
        Rectangle {
            id: torenLogoBtn
            visible: Config.options.bar.sections.launcher
            readonly property bool hovered: logoMouse.containsMouse
            implicitWidth: root.workspaceButtonWidth + 2
            implicitHeight: root.workspaceButtonWidth
            radius: Appearance.rounding.verysmall
            color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, logoMouse.containsMouse ? 0.91 : 1)
            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }

            Image {
                anchors.centerIn: parent
                width: 18
                height: 18
                source: Appearance.m3colors.darkmode 
                    ? Quickshell.shellPath("assets/icons/toren-logo.svg") 
                    : Quickshell.shellPath("assets/icons/toren-logo-dark.svg")
                fillMode: Image.PreserveAspectFit
                smooth: true
                scale: logoMouse.pressed ? 0.9 : logoMouse.containsMouse ? 1.15 : 1
                Behavior on scale {
                    NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 2.5 }
                }
            }

            MouseArea {
                id: logoMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: event => {
                    if (event.button === Qt.RightButton) {
                        Quickshell.execDetached(["toren-shell", "hub", "open"]);
                    } else {
                        GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
                    }
                }
            }

            StyledToolTip {
                extraVisibleCondition: logoMouse.containsMouse
                text: Translation.tr("TOREN Menu (Super)")
            }
        }

        Repeater {
            model: Config.options.bar.sections.workspaces ? root.shownIds : []

            delegate: Item {
                id: ws
                required property int modelData
                required property int index
                readonly property bool active: modelData === root.activeId
                readonly property var mainWindow: HyprlandData.biggestWindowForWorkspace(modelData)
                readonly property bool hovered: root.hoveredIndex === index
                readonly property bool nearHovered: root.hoveredIndex >= 0 && Math.abs(root.hoveredIndex - index) === 1

                // Animated once here; the dot and its cell both follow it, so
                // the gaps between dots stay even while they stretch.
                property real length: wsMouse.pressed ? (ws.active ? 22 : 11)
                    : ws.active ? (ws.hovered ? 30 : 26)
                    : ws.hovered ? 16
                    : ws.nearHovered ? 8 : 6
                property real thickness: wsMouse.pressed ? 6 : ws.hovered ? 8 : 6
                Behavior on length {
                    NumberAnimation { duration: 320; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
                }
                Behavior on thickness {
                    NumberAnimation { duration: 320; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
                }

                implicitWidth: root.numbered || root.vertical ? root.workspaceButtonWidth : ws.length + 8
                implicitHeight: root.numbered || !root.vertical ? root.workspaceButtonWidth : ws.length + 8

                Rectangle { // the number's plate: filled for the active one in "blocks"
                    visible: root.numbered
                    anchors.centerIn: parent
                    width: 22
                    height: 22
                    radius: Appearance.corner(4)
                    color: ws.active && root.design === "blocks" ? Appearance.colors.colPrimary
                        : ColorUtils.transparentize(Appearance.colors.colOnLayer0, ws.hovered ? 0.88 : 1)
                    StyledText {
                        anchors.centerIn: parent
                        text: ws.modelData
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        font.weight: ws.active ? Font.DemiBold : Font.Normal
                        color: !ws.active ? Appearance.colors.colSubtext
                            : root.design === "blocks" ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                    }
                }
                Rectangle { // "line": a mark at the bar's edge beside the active number
                    visible: root.design === "line" && ws.active
                    width: root.vertical ? 2 : 14
                    height: root.vertical ? 14 : 2
                    color: Appearance.colors.colPrimary
                    x: root.vertical ? (Config.options.bar.bottom ? parent.width + 2 : -4) : (parent.width - width) / 2
                    y: root.vertical ? (parent.height - height) / 2 : (Config.options.bar.bottom ? parent.height : -2)
                }

                Rectangle { // glow
                    visible: !root.numbered
                    anchors.centerIn: parent
                    width: root.vertical ? ws.thickness + 8 : ws.length + 8
                    height: root.vertical ? ws.length + 8 : ws.thickness + 8
                    radius: Math.min(width, height) / 2
                    color: ws.active ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                    opacity: ws.hovered ? 0.16 : 0
                    scale: ws.hovered ? 1 : 0.5
                    Behavior on opacity {
                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                    }
                    Behavior on scale {
                        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
                    }
                }

                Rectangle {
                    visible: !root.numbered
                    anchors.centerIn: parent
                    width: root.vertical ? ws.thickness : ws.length
                    height: root.vertical ? ws.length : ws.thickness
                    radius: ws.thickness / 2
                    color: ws.active
                        ? Appearance.colors.colPrimary
                        : ColorUtils.transparentize(Appearance.colors.colOnLayer0, ws.hovered ? 0.1 : ws.nearHovered ? 0.5 : 0.62)
                    Behavior on color {
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                    }
                }

                MouseArea {
                    id: wsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    onContainsMouseChanged: {
                        if (containsMouse)
                            root.hoveredIndex = ws.index;
                        else if (root.hoveredIndex === ws.index)
                            root.hoveredIndex = -1;
                    }
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: HyprDispatch.run(`workspace ${ws.modelData}`)
                }

                StyledToolTip {
                    extraVisibleCondition: wsMouse.containsMouse
                    text: ws.mainWindow ? `${ws.modelData}: ${ws.mainWindow.title || ws.mainWindow.class}` : Translation.tr("Workspace %1").arg(ws.modelData)
                }
            }
        }
    }
}
