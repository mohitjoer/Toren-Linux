import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

/** The clipboard window (Super+Shift+C): every copied text and image. */
Scope {
    id: root

    // Connect to the history when the shell starts, not on the first open.
    readonly property int count: ClipboardHistory.entries.length

    Loader {
        active: GlobalStates.clipboardOpen

        sourceComponent: PanelWindow {
            id: panel
            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:clipboard"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            function close(): void { GlobalStates.clipboardOpen = false; }

            MouseArea { // Click outside
                anchors.fill: parent
                onClicked: panel.close()
            }

            StyledRectangularShadow {
                target: card
            }
            Rectangle {
                id: card
                anchors {
                    horizontalCenter: parent.horizontalCenter
                    bottom: parent.bottom
                    bottomMargin: 16
                }
                width: Math.min(720, parent.width - 40)
                height: Math.min(400, parent.height - 120)
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: Appearance.colors.colLayer0Border
                radius: Appearance.rounding.windowRounding

                MouseArea { // Clicks on the card stay on the card
                    anchors.fill: parent
                }
                ClipboardContent {
                    anchors.fill: parent
                    anchors.margins: 12
                    onCloseRequested: panel.close()
                }
            }
        }
    }
}
