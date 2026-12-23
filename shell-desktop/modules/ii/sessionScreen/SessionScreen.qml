import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root
    property var focusedScreen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name)

    Loader {
        id: sessionLoader
        active: GlobalStates.sessionOpen
        onActiveChanged: {
            if (sessionLoader.active)
                SessionWarnings.refresh();
        }

        Connections {
            target: GlobalStates
            function onScreenLockedChanged() {
                if (GlobalStates.screenLocked) {
                    GlobalStates.sessionOpen = false;
                }
            }
        }

        sourceComponent: PanelWindow { // Session menu
            id: sessionRoot
            visible: sessionLoader.active
            property bool shown: false
            Component.onCompleted: shown = true

            function hide() {
                GlobalStates.sessionOpen = false;
            }

            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:session"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            color: Qt.rgba(0, 0, 0, 0.5)

            anchors {
                top: true
                left: true
                right: true
            }

            implicitWidth: root.focusedScreen?.width ?? 0
            implicitHeight: root.focusedScreen?.height ?? 0

            MouseArea {
                id: sessionMouseArea
                anchors.fill: parent
                onClicked: {
                    sessionRoot.hide();
                }
            }

            Rectangle {
                id: sessionCard
                anchors.centerIn: parent
                implicitWidth: contentColumn.implicitWidth + 24 * 2
                implicitHeight: contentColumn.implicitHeight + 24 * 2
                radius: Appearance.rounding.large
                color: ColorUtils.transparentize(Appearance.colors.colLayer0Base, 0.18)
                border.width: 1
                border.color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.88)

                opacity: sessionRoot.shown ? 1 : 0
                scale: sessionRoot.shown ? 1 : 0.96
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                Behavior on scale {
                    animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
                }

                MouseArea { // Clicks on the card must not close the menu
                    anchors.fill: parent
                }

                ColumnLayout {
                    id: contentColumn
                    anchors.centerIn: parent
                    spacing: 22

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Escape) {
                            sessionRoot.hide();
                        }
                    }

                    RowLayout { // Header: who and how long, then the time
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        spacing: 16

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.huge
                                font.weight: Font.DemiBold
                                text: SystemInfo.username
                            }
                            StyledText {
                                color: Appearance.colors.colSubtext
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                text: Translation.tr("Up %1").arg(DateTime.uptime)
                            }
                        }

                        ColumnLayout {
                            spacing: 2
                            StyledText {
                                Layout.alignment: Qt.AlignRight
                                font.pixelSize: Appearance.font.pixelSize.huge
                                font.weight: Font.DemiBold
                                text: DateTime.time
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignRight
                                color: Appearance.colors.colSubtext
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                text: DateTime.collapsedCalendarFormat
                            }
                        }
                    }

                    RowLayout {
                        spacing: 10

                        SessionActionButton {
                            id: sessionLock
                            focus: true
                            buttonIcon: "lock"
                            buttonText: Translation.tr("Lock")
                            onClicked: {
                                Session.lock();
                                sessionRoot.hide();
                            }
                            KeyNavigation.right: sessionSleep
                        }
                        SessionActionButton {
                            id: sessionSleep
                            buttonIcon: "dark_mode"
                            buttonText: Translation.tr("Sleep")
                            onClicked: {
                                Session.suspend();
                                sessionRoot.hide();
                            }
                            KeyNavigation.left: sessionLock
                            KeyNavigation.right: sessionLogout
                        }
                        SessionActionButton {
                            id: sessionLogout
                            buttonIcon: "logout"
                            buttonText: Translation.tr("Logout")
                            onClicked: {
                                Session.logout();
                                sessionRoot.hide();
                            }
                            KeyNavigation.left: sessionSleep
                            KeyNavigation.right: sessionReboot
                        }
                        Rectangle { // Session | power
                            Layout.preferredWidth: 1
                            Layout.preferredHeight: 56
                            Layout.leftMargin: 6
                            Layout.rightMargin: 6
                            color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.88)
                        }
                        SessionActionButton {
                            id: sessionReboot
                            buttonIcon: "restart_alt"
                            buttonText: Translation.tr("Reboot")
                            onClicked: {
                                Session.reboot();
                                sessionRoot.hide();
                            }
                            KeyNavigation.left: sessionLogout
                            KeyNavigation.right: sessionFirmwareReboot
                        }
                        SessionActionButton {
                            id: sessionFirmwareReboot
                            buttonIcon: "settings_applications"
                            buttonText: Translation.tr("BIOS Setup")
                            onClicked: {
                                Session.rebootToFirmware();
                                sessionRoot.hide();
                            }
                            KeyNavigation.left: sessionReboot
                            KeyNavigation.right: sessionShutdown
                        }
                        SessionActionButton {
                            id: sessionShutdown
                            destructive: true
                            buttonIcon: "power_settings_new"
                            buttonText: Translation.tr("Shutdown")
                            onClicked: {
                                Session.poweroff();
                                sessionRoot.hide();
                            }
                            KeyNavigation.left: sessionFirmwareReboot
                        }
                    }
                }
            }

            ColumnLayout {
                anchors {
                    top: sessionCard.bottom
                    topMargin: 14
                    horizontalCenter: sessionCard.horizontalCenter
                }
                spacing: 10

                Loader {
                    Layout.alignment: Qt.AlignHCenter
                    active: SessionWarnings.downloadRunning
                    visible: active
                    sourceComponent: DescriptionLabel {
                        text: Translation.tr("There might be a download in progress. Check your Downloads folder.")
                        textColor: Appearance.m3colors.m3onErrorContainer
                        color: Appearance.m3colors.m3errorContainer
                    }
                }

                Loader {
                    Layout.alignment: Qt.AlignHCenter
                    active: SessionWarnings.packageManagerRunning
                    visible: active
                    sourceComponent: DescriptionLabel {
                        text: Translation.tr("Your package manager is running")
                        textColor: Appearance.m3colors.m3onErrorContainer
                        color: Appearance.m3colors.m3errorContainer
                    }
                }
            }
        }
    }

    component DescriptionLabel: Rectangle {
        id: descriptionLabel
        property string text
        property color textColor: Appearance.colors.colOnTooltip
        color: Appearance.colors.colTooltip
        clip: true
        radius: Appearance.rounding.small
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant
        implicitHeight: descriptionLabelText.implicitHeight + 10 * 2
        implicitWidth: descriptionLabelText.implicitWidth + 15 * 2

        Behavior on implicitWidth {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        StyledText {
            id: descriptionLabelText
            anchors.centerIn: parent
            color: descriptionLabel.textColor
            text: descriptionLabel.text
        }
    }

    IpcHandler {
        target: "session"

        function toggle(): void {
            GlobalStates.sessionOpen = !GlobalStates.sessionOpen;
        }

        function close(): void {
            GlobalStates.sessionOpen = false;
        }

        function open(): void {
            GlobalStates.sessionOpen = true;
        }
    }

    GlobalShortcut {
        name: "sessionToggle"
        description: "Toggles session screen on press"

        onPressed: {
            GlobalStates.sessionOpen = !GlobalStates.sessionOpen;
        }
    }

    GlobalShortcut {
        name: "sessionOpen"
        description: "Opens session screen on press"

        onPressed: {
            GlobalStates.sessionOpen = true;
        }
    }

    GlobalShortcut {
        name: "sessionClose"
        description: "Closes session screen on press"

        onPressed: {
            GlobalStates.sessionOpen = false;
        }
    }
}
