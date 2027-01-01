import QtQuick
import Quickshell.Services.UPower
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.bar as Bar

Item { // Bar content region
    id: root

    property var screen: root.QsWindow.window?.screen
    property var brightnessMonitor: Brightness.getMonitorForScreen(screen)

    readonly property var sections: Config.options.bar.sections

    component Rule: Rectangle {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 4
        Layout.bottomMargin: 4
        implicitWidth: 16
        implicitHeight: 1
        color: Appearance.colors.colOutlineVariant
    }

    // Background shadow
    Loader {
        active: Config.options.bar.showBackground && Config.options.bar.cornerStyle === 1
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
        color: Config.options.bar.showBackground ? Appearance.barColor : "transparent"
        radius: Config.options.bar.cornerStyle === 1 ? Appearance.rounding.windowRounding : 0
        border.width: Config.options.bar.cornerStyle === 1 ? 1 : 0
        border.color: Appearance.colors.colLayer0Border
    }

    FocusedScrollMouseArea { // The top half | scroll to change brightness
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
        }
        height: root.height / 2

        onScrollDown: Brightness.decreaseBrightness()
        onScrollUp: Brightness.increaseBrightness()
        onMovedAway: GlobalStates.osdBrightnessOpen = false
    }

    FocusedScrollMouseArea { // The bottom half | scroll to change volume
        anchors {
            bottom: parent.bottom
            left: parent.left
            right: parent.right
        }
        height: root.height / 2

        onScrollDown: Audio.decrementVolume()
        onScrollUp: Audio.incrementVolume()
        onMovedAway: GlobalStates.osdVolumeOpen = false
    }

    // From the top: where you are and what is open.
    ColumnLayout {
        anchors {
            top: parent.top
            topMargin: 8 + (barBackground.anchors.margins ?? 0)
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 6

        Bar.BarGroup {
            vertical: true
            padding: 2
            visible: root.sections.launcher || root.sections.workspaces
            Bar.Workspaces {
                vertical: true
                MouseArea { // Right-click to toggle overview
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    onPressed: GlobalStates.overviewOpen = !GlobalStates.overviewOpen
                }
            }
        }

        Rule { visible: root.sections.apps && Appearance.barDesign !== "pills" }

        Bar.BarGroup {
            vertical: true
            padding: 4
            visible: root.sections.apps
            Bar.BarApps {
                vertical: true
                Layout.alignment: Qt.AlignHCenter
            }
        }

        Bar.BarGroup {
            vertical: true
            padding: 6
            visible: root.sections.media && MprisController.activePlayer !== null
            VerticalMedia {
                Layout.fillWidth: true
                Layout.fillHeight: false
            }
        }
    }

    // From the bottom: the computer's state.
    ColumnLayout {
        anchors {
            bottom: parent.bottom
            bottomMargin: 8 + (barBackground.anchors.margins ?? 0)
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 6

        Bar.RecordMark {
            vertical: true
            Layout.alignment: Qt.AlignHCenter
        }

        Bar.SysTray {
            visible: root.sections.tray
            vertical: true
            Layout.alignment: Qt.AlignHCenter
            Layout.fillHeight: false
            invertSide: Config.options.bar.bottom
        }

        Bar.BarGroup {
            vertical: true
            padding: 6
            visible: root.sections.usage
            Resources {
                Layout.fillWidth: true
                Layout.fillHeight: false
            }
        }

        Bar.BarGroup {
            vertical: true
            padding: 4
            visible: root.sections.clock
            VerticalClockWidget {
                Layout.fillWidth: true
                Layout.fillHeight: false
            }
        }

        Rule { visible: root.sections.clock && root.sections.status && Appearance.barDesign !== "pills" }

        Bar.BarGroup {
            vertical: true
            padding: 4
            visible: root.sections.status || (root.sections.battery && Battery.available) || root.sections.power

            ColumnLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 0

                // These open the control panel, where each of them is set.
                component StatusIcon: Bar.BarIcon {
                    on: GlobalStates.sidebarRightOpen
                    onClicked: GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen
                }

                Bar.HyprlandXkbIndicator {
                    vertical: true
                    visible: root.sections.status
                    Layout.alignment: Qt.AlignHCenter
                    color: Appearance.colors.colOnLayer0
                }
                StatusIcon {
                    visible: root.sections.status
                    symbol: Network.materialSymbol
                    tip: Network.networkName || Translation.tr("Network")
                }
                StatusIcon {
                    visible: root.sections.status && BluetoothStatus.available
                    symbol: BluetoothStatus.connected ? "bluetooth_connected" : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
                    tip: Translation.tr("Bluetooth")
                }
                Bar.BarIcon { // only while it is muted, as on the lying bar
                    visible: root.sections.status && (Audio.sink?.audio?.muted ?? false)
                    symbol: "volume_off"
                    tint: Appearance.colors.colError
                    tip: Translation.tr("Muted")
                    onClicked: Audio.toggleMute()
                }
                Bar.BarIcon {
                    visible: root.sections.status && (Audio.source?.audio?.muted ?? false)
                    symbol: "mic_off"
                    tint: Appearance.colors.colError
                    tip: Translation.tr("Microphone off")
                    onClicked: GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen
                }
                MouseArea { // Notifications: only while there are some, or they are silenced
                    visible: root.sections.status && (Notifications.silent || Notifications.unread > 0)
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 28
                    implicitHeight: 26
                    cursorShape: Qt.PointingHandCursor
                    onClicked: GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen
                    Bar.NotificationUnreadCount { anchors.centerIn: parent; color: Appearance.colors.colOnLayer0 }
                }
                Bar.BarIcon { // Power profile: click for the next one
                    visible: root.sections.status
                    readonly property int profile: PowerProfileService.profile
                    symbol: profile === PowerProfile.PowerSaver ? "energy_savings_leaf"
                        : profile === PowerProfile.Performance ? "local_fire_department" : "airwave"
                    tint: profile === PowerProfile.Performance ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                    tip: Translation.tr("Power mode")
                    onClicked: PowerProfileService.cycle()
                }
                MouseArea {
                    id: battery
                    visible: root.sections.battery && Battery.available
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 28
                    implicitHeight: batteryColumn.implicitHeight + 6
                    hoverEnabled: !Config.options.bar.tooltips.clickToShow
                    Column {
                        id: batteryColumn
                        anchors.centerIn: parent
                        spacing: 2
                        Bar.BatteryRing { anchors.horizontalCenter: parent.horizontalCenter }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Math.round(Battery.percentage * 100)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                        }
                    }
                    Bar.BatteryPopup { hoverTarget: battery }
                }
                Bar.BarIcon {
                    visible: root.sections.power
                    symbol: "power_settings_new"
                    tip: Translation.tr("Power")
                    onClicked: GlobalStates.sessionOpen = !GlobalStates.sessionOpen
                }
            }
        }
    }
}
