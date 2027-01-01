pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.sidebarRight.calendar
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    PanelWindow {
        id: panelWindow
        visible: GlobalStates.calendarOpen

        WlrLayershell.namespace: "quickshell:calendarPopup"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: GlobalStates.calendarOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"

        mask: Region {
            item: GlobalStates.calendarOpen ? popupCard : null
        }

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        onVisibleChanged: {
            if (visible) {
                GlobalFocusGrab.addDismissable(panelWindow);
            } else {
                GlobalFocusGrab.removeDismissable(panelWindow);
            }
        }

        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                GlobalStates.calendarOpen = false;
            }
        }

        // Fullscreen backdrop click-to-dismiss
        MouseArea {
            anchors.fill: parent
            onClicked: {
                GlobalStates.calendarOpen = false;
            }
        }

        // The popup card itself
        Item {
            id: popupCardWrapper
            // By x and y, not anchors: swapping anchors when the bar moves leaves the
            // item with the height of a closed window, 0, half behind the bar.
            readonly property real edge: 6 - Appearance.sizes.elevationMargin
            readonly property bool vertical: Config.options.bar.vertical
            readonly property bool atEnd: Config.options.bar.bottom
            x: !vertical ? (parent.width - width) / 2 : atEnd ? parent.width - width - edge : edge
            // a standing bar has its clock at the lower end
            y: vertical || atEnd ? parent.height - height - edge : edge
            width: implicitWidth
            height: implicitHeight
            implicitWidth: popupCard.implicitWidth + Appearance.sizes.elevationMargin * 2
            implicitHeight: popupCard.implicitHeight + Appearance.sizes.elevationMargin * 2

            StyledRectangularShadow {
                target: popupCard
            }

            Rectangle {
                id: popupCard
                anchors.centerIn: parent
                implicitWidth: 380
                implicitHeight: cardContentLayout.implicitHeight + 32
                radius: Appearance.rounding.large
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.88)
                clip: true

                // Consume clicks within card
                MouseArea {
                    anchors.fill: parent
                    onClicked: {}
                }

                focus: GlobalStates.calendarOpen
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        GlobalStates.calendarOpen = false;
                        event.accepted = true;
                    }
                }

                ColumnLayout {
                    id: cardContentLayout
                    anchors {
                        fill: parent
                        margins: 16
                    }
                    spacing: 12

                    // Header: Time, Date & Close Button
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        ColumnLayout {
                            spacing: 2
                            StyledText {
                                text: DateTime.time
                                font.pixelSize: Appearance.font.pixelSize.huge
                                font.weight: Font.DemiBold
                            }
                            StyledText {
                                text: Qt.locale().toString(DateTime.clock.date, "dddd, MMMM d, yyyy")
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                color: Appearance.colors.colSubtext
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                        }

                        RippleButton {
                            implicitWidth: 32
                            implicitHeight: 32
                            buttonRadius: Appearance.rounding.full
                            colBackground: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.93)
                            colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.87)
                            colRipple: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.8)
                            onClicked: GlobalStates.calendarOpen = false

                            contentItem: MaterialSymbol {
                                horizontalAlignment: Text.AlignHCenter
                                text: "close"
                                iconSize: 16
                                color: Appearance.colors.colOnLayer1
                            }
                        }
                    }

                    // Framed content card
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 332
                        radius: Appearance.rounding.small
                        color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.96)
                        clip: true

                        CalendarWidget {
                            anchors.fill: parent
                            anchors.margins: 10
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "calendar"

        function toggle(): void {
            GlobalStates.calendarOpen = !GlobalStates.calendarOpen;
        }

        function close(): void {
            GlobalStates.calendarOpen = false;
        }

        function open(): void {
            GlobalStates.calendarOpen = true;
        }
    }

    GlobalShortcut {
        name: "calendarToggle"
        description: "Toggles calendar on press"

        onPressed: {
            GlobalStates.calendarOpen = !GlobalStates.calendarOpen;
        }
    }
}
