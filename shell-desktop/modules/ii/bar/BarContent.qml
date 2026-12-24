import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

// Toren: The bar's layout.
// Left: the workspaces, then media while a player has a track (no active
// window title).
// Centre: the clock and date, alone. Right, from the end: the battery, the
// resources, the status indicators (they open the control menu),
// the tray. The original util buttons (screen snip, keyboard, brightness)
// are not on the bar. Only the buttons open the sidebars.
Item { // Bar content region
    id: root

    property var screen: root.QsWindow.window?.screen
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen)
    readonly property int activeWorkspaceId: monitor?.activeWorkspace?.id ?? 1
    property var workspaceLayouts: ({})
    readonly property string activeLayout: root.workspaceLayouts[String(root.activeWorkspaceId)] ?? ""
    readonly property var layoutIconMap: ({
        "tile": "dashboard", "scroll": "view_week", "master": "view_quilt",
        "monocle": "crop_square", "float": "filter_none"
    })
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/toren/layouts.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.workspaceLayouts = JSON.parse(text()).workspaces ?? {};
            } catch (e) {
                root.workspaceLayouts = {};
            }
        }
        onLoadFailed: root.workspaceLayouts = {}
    }
    property var brightnessMonitor: Brightness.getMonitorForScreen(screen)
    property real useShortenedForm: (Appearance.sizes.barHellaShortenScreenWidthThreshold >= screen?.width) ? 2 : (Appearance.sizes.barShortenScreenWidthThreshold >= screen?.width) ? 1 : 0
    readonly property int centerSideModuleWidth: (useShortenedForm == 2) ? Appearance.sizes.barCenterSideModuleWidthHellaShortened : (useShortenedForm == 1) ? Appearance.sizes.barCenterSideModuleWidthShortened : Appearance.sizes.barCenterSideModuleWidth

    component VerticalBarSeparator: Rectangle {
        Layout.topMargin: Appearance.sizes.baseBarHeight / 3
        Layout.bottomMargin: Appearance.sizes.baseBarHeight / 3
        Layout.fillHeight: true
        implicitWidth: 1
        color: Appearance.colors.colOutlineVariant
    }

    // Background shadow
    Loader {
        active: Config.options.bar.showBackground && Config.options.bar.cornerStyle === 1 && Config.options.bar.floatStyleShadow
        anchors.fill: barBackground
        sourceComponent: StyledRectangularShadow {
            anchors.fill: undefined // The loader's anchors act on this, and this should not have any anchor
            target: barBackground
        }
    }
    // Background
    Rectangle {
        id: barBackground
        anchors {
            fill: parent
            margins: Config.options.bar.cornerStyle === 1 ? (Appearance.sizes.hyprlandGapsOut) : 0 // idk why but +1 is needed
        }
        color: Config.options.bar.showBackground ? Appearance.colors.colLayer0 : "transparent"
        radius: Config.options.bar.cornerStyle === 1 ? Appearance.rounding.windowRounding : 0
        border.width: Config.options.bar.cornerStyle === 1 ? 1 : 0
        border.color: Appearance.colors.colLayer0Border
    }

    FocusedScrollMouseArea { // Left side | scroll to change brightness
        id: barLeftSideMouseArea

        anchors {
            top: parent.top
            bottom: parent.bottom
            left: parent.left
            right: middleSection.left
        }
        implicitWidth: leftSectionRowLayout.implicitWidth
        implicitHeight: Appearance.sizes.baseBarHeight

        // No scroll or click action: volume and brightness are sliders in the
        // control menu (the right sidebar), and only its button opens it.

        // Visual content

        RowLayout {
            id: leftSectionRowLayout
            anchors.fill: parent
            spacing: 0

            BarGroup { // Workspaces, at the start of the bar
                id: workspacesGroup
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 8
                padding: workspacesWidget.widgetPadding

                Workspaces {
                    id: workspacesWidget
                    Layout.fillHeight: true
                    MouseArea {
                        // Right-click to toggle overview
                        anchors.fill: parent
                        acceptedButtons: Qt.RightButton

                        onPressed: event => {
                            if (event.button === Qt.RightButton) {
                                GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
                            }
                        }
                    }
                }
            }

            // Media, second from the start, while a player has a track or is playing
            BarGroup {
                id: mediaGroup
                visible: !!MprisController.activePlayer && (
                    MprisController.activePlayer.isPlaying ||
                    (MprisController.activePlayer.trackTitle ?? "").trim() !== ""
                )
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 6
                padding: 4

                Media {
                    Layout.fillHeight: true
                }
            }

            Item {
                Layout.fillWidth: true
            }
        }
    }

    Row { // Middle section
        id: middleSection
        anchors {
            top: parent.top
            bottom: parent.bottom
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 4

        MouseArea {
            id: rightCenterGroup
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: rightCenterGroupContent.implicitWidth
            implicitHeight: rightCenterGroupContent.implicitHeight
            cursorShape: Qt.PointingHandCursor

            onClicked: {
                GlobalStates.calendarOpen = !GlobalStates.calendarOpen;
            }

            BarGroup {
                id: rightCenterGroupContent
                anchors.fill: parent

                ClockWidget {
                    showDate: (Config.options.bar.verbose && root.useShortenedForm < 2)
                    Layout.alignment: Qt.AlignVCenter
                    Layout.fillWidth: true
                }

            }
        }
    }

    FocusedScrollMouseArea { // Right side | scroll to change volume
        id: barRightSideMouseArea

        anchors {
            top: parent.top
            bottom: parent.bottom
            left: middleSection.right
            right: parent.right
        }
        implicitWidth: rightSectionRowLayout.implicitWidth
        implicitHeight: Appearance.sizes.baseBarHeight

        onScrollDown: Audio.decrementVolume()
        onScrollUp: Audio.incrementVolume()

        // Visual content

        RowLayout {
            id: rightSectionRowLayout
            anchors.fill: parent
            spacing: 5
            layoutDirection: Qt.RightToLeft

            RippleButton { // Unified quick settings & status capsule, at the very end of the bar
                id: rightSidebarButton

                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: 10
                Layout.fillWidth: false

                implicitWidth: indicatorsRowLayout.implicitWidth + 24
                implicitHeight: 24

                buttonRadius: Appearance.rounding.full
                // Part of the bar: no background of its own until it is hovered
                // or the panel it opens is showing.
                readonly property color accent: Appearance.colors.colPrimary
                readonly property color ink: Appearance.colors.colOnLayer0
                colBackground: ColorUtils.transparentize(ink, 1)
                colBackgroundHover: ColorUtils.transparentize(ink, 0.93)
                colRipple: ColorUtils.transparentize(ink, 0.8)
                colBackgroundToggled: ColorUtils.transparentize(accent, 0.82)
                colBackgroundToggledHover: ColorUtils.transparentize(accent, 0.76)
                colRippleToggled: ColorUtils.transparentize(accent, 0.65)
                toggled: GlobalStates.sidebarRightOpen
                property color colText: ink
                readonly property color colOff: Appearance.colors.colSubtext

                Behavior on colText {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                onClicked: {
                    GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
                }

                WheelHandler {
                    onWheel: event => {
                        if (event.angleDelta.y > 0)
                            Audio.incrementVolume();
                        else
                            Audio.decrementVolume();
                    }
                }

                RowLayout {
                    id: indicatorsRowLayout
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    MaterialSymbol { // Network
                        Layout.alignment: Qt.AlignVCenter
                        text: Network.materialSymbol
                        iconSize: 16
                        fill: 1
                        color: Network.wifiStatus === "disabled" && !Network.ethernet ? rightSidebarButton.colOff : rightSidebarButton.colText
                    }

                    MaterialSymbol { // Bluetooth
                        Layout.alignment: Qt.AlignVCenter
                        visible: true
                        text: BluetoothStatus.connected ? "bluetooth_connected" : (BluetoothStatus.available && !BluetoothStatus.enabled) ? "bluetooth_disabled" : "bluetooth"
                        iconSize: 16
                        fill: 1
                        color: BluetoothStatus.enabled ? rightSidebarButton.colText : rightSidebarButton.colOff
                    }

                    Revealer { // Sound: only while it is muted
                        reveal: Audio.sink?.audio?.muted ?? false
                        Layout.fillHeight: true
                        Layout.alignment: Qt.AlignVCenter
                        MaterialSymbol {
                            text: "volume_off"
                            iconSize: 16
                            fill: 1
                            color: Appearance.colors.colError
                        }
                    }

                    Revealer {
                        reveal: Audio.source?.audio?.muted ?? false
                        Layout.fillHeight: true
                        Layout.alignment: Qt.AlignVCenter
                        MaterialSymbol {
                            text: "mic_off"
                            iconSize: 16
                            fill: 1
                            color: Appearance.colors.colError
                        }
                    }

                    HyprlandXkbIndicator {
                        Layout.alignment: Qt.AlignVCenter
                        color: rightSidebarButton.colText
                    }

                    Revealer {
                        reveal: Notifications.silent || Notifications.unread > 0
                        Layout.fillHeight: true
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: reveal ? notificationUnreadCount.implicitHeight : 0
                        implicitWidth: reveal ? notificationUnreadCount.implicitWidth : 0
                        NotificationUnreadCount {
                            id: notificationUnreadCount
                        }
                    }

                    MaterialSymbol { // Power profile: click for the next one
                        id: powerProfileIcon
                        Layout.alignment: Qt.AlignVCenter
                        readonly property int profile: PowerProfileService.profile
                        text: profile === PowerProfile.PowerSaver ? "energy_savings_leaf"
                            : profile === PowerProfile.Performance ? "local_fire_department" : "airwave"
                        iconSize: 16
                        fill: 1
                        color: profile === PowerProfile.Performance || powerProfileMouse.containsMouse
                            ? Appearance.colors.colPrimary : rightSidebarButton.colText

                        MouseArea {
                            id: powerProfileMouse
                            anchors.fill: parent
                            anchors.margins: -4
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: PowerProfileService.cycle()
                        }
                        StyledToolTip {
                            extraVisibleCondition: powerProfileMouse.containsMouse
                            text: Translation.tr("Power profile: %1. Click to change").arg(
                                powerProfileIcon.profile === PowerProfile.PowerSaver ? Translation.tr("Battery saver")
                                : powerProfileIcon.profile === PowerProfile.Performance ? Translation.tr("Performance")
                                : Translation.tr("Balanced"))
                        }
                    }

                    RowLayout { // Battery: a ring, then the figure
                        id: batteryGroup
                        visible: Battery.available
                        Layout.alignment: Qt.AlignVCenter
                        Layout.leftMargin: 2
                        spacing: 6

                        readonly property bool isCharging: Battery.isCharging
                        readonly property real percentage: Math.max(0, Math.min(1, Battery.percentage))
                        readonly property bool isLow: !isCharging && percentage <= (Config.options?.battery?.low ?? 20) / 100
                        readonly property color levelColor: isCharging ? Appearance.colors.colPrimary
                            : isLow ? Appearance.colors.colError
                            : rightSidebarButton.colText

                        Item { // ring: the arc is the charge
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 18
                            implicitHeight: 18

                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer

                                ShapePath { // track
                                    strokeWidth: 2.5
                                    strokeColor: ColorUtils.transparentize(batteryGroup.levelColor, 0.78)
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
                                    strokeColor: batteryGroup.levelColor
                                    fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap
                                    PathAngleArc {
                                        centerX: 9; centerY: 9
                                        radiusX: 7.5; radiusY: 7.5
                                        startAngle: -90
                                        sweepAngle: 360 * batteryGroup.percentage
                                    }
                                }
                            }
                            MaterialSymbol {
                                anchors.centerIn: parent
                                visible: batteryGroup.isCharging
                                text: "bolt"
                                fill: 1
                                iconSize: 11
                                color: batteryGroup.levelColor
                            }
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            text: `${Math.round(batteryGroup.percentage * 100)}%`
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            font.weight: Font.Medium
                            color: batteryGroup.isLow ? batteryGroup.levelColor : rightSidebarButton.colText
                        }

                        BatteryPopup {
                            id: batteryPopup
                            hoverTarget: batteryGroup
                        }
                    }
                }
            }

            BarGroup { // Resources, to the left of the status pill
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: 4
                Resources {
                    alwaysShowAllResources: root.useShortenedForm === 2
                }
            }

            BarGroup { // Per-workspace layout switcher (right side)
                visible: root.activeLayout !== ""
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: 4
                padding: 2

                Rectangle {
                    id: layoutMark
                    implicitWidth: 24
                    implicitHeight: 24
                    radius: Appearance.corner(4)
                    color: layoutMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.layoutIconMap[root.activeLayout] ?? "dashboard"
                        iconSize: 15
                        color: layoutMouse.containsMouse ? Appearance.colors.colOnLayer1 : Appearance.colors.colSubtext
                    }

                    MouseArea {
                        id: layoutMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton
                        onClicked: Quickshell.execDetached(["toren", "layout", "next"])
                    }
                }
            }

            // While the screen is recorded: a red timer, and a click stops it.
            Rectangle {
                id: recordMark
                property int startedAt: 0
                property int elapsed: 0
                visible: startedAt > 0
                implicitWidth: recordRow.implicitWidth + 16
                implicitHeight: 24
                radius: Appearance.corner(4)
                color: recordMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                Accessible.role: Accessible.Button
                Accessible.name: Translation.tr("Stop recording")

                function tick() { elapsed = Math.max(0, Math.floor(Date.now() / 1000) - startedAt); }

                FileView {
                    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/toren-recording"
                    watchChanges: true
                    printErrors: false
                    onFileChanged: reload()
                    onLoaded: { recordMark.startedAt = parseInt(text()) || 0; recordMark.tick(); }
                    onLoadFailed: recordMark.startedAt = 0
                }
                Timer {
                    interval: 1000
                    repeat: true
                    running: recordMark.visible
                    onTriggered: recordMark.tick()
                }
                RowLayout {
                    id: recordRow
                    anchors.centerIn: parent
                    spacing: 6
                    Rectangle {
                        implicitWidth: 9
                        implicitHeight: 9
                        radius: width / 2
                        color: "#e2342a"
                    }
                    StyledText {
                        text: Math.floor(recordMark.elapsed / 60) + ":" + String(recordMark.elapsed % 60).padStart(2, "0")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnLayer1
                    }
                }
                MouseArea {
                    id: recordMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Quickshell.execDetached([Directories.recordScriptPath])
                }
                StyledToolTip {
                    extraVisibleCondition: recordMouse.containsMouse
                    text: Translation.tr("Stop recording")
                }
            }

            SysTray {
                visible: root.useShortenedForm === 0
                Layout.fillWidth: false
                Layout.fillHeight: true
                invertSide: Config?.options.bar.bottom
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }
    }
}
