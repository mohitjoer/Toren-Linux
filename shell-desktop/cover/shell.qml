// The boot logo from the moment the compositor draws until the desktop is up, so
// that the screen does not go black in between. A program of its own, because it has
// to be there while the desktop loads; that is why it uses none of its files.
//
// The desktop says it is up by making the file below (shell.qml), and toren-session
// removes it before the compositor starts. After eight seconds the cover goes anyway,
// and it never takes a key or a click.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    property bool up: false

    Process {
        running: true
        command: ["sh", "-c", "i=0; while [ ! -e \"$1\" ] && [ $i -lt 160 ]; do sleep 0.05; i=$((i + 1)); done", "sh", Quickshell.env("XDG_RUNTIME_DIR") + "/toren-desktop-up"]
        onExited: root.up = true
    }

    Timer {
        running: root.up
        interval: 300
        onTriggered: Qt.quit()
    }
    Timer {
        running: true
        interval: 9000
        onTriggered: Qt.quit()
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: window

            required property var modelData

            screen: modelData
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "session-cover"
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            Rectangle {
                anchors.fill: parent
                color: "#000000"
                opacity: root.up ? 0 : 1

                Behavior on opacity {
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }

                // As large as the boot splash and `toren login-splash` draw it: a fifth
                // of the screen's height, never enlarged.
                Image {
                    anchors.centerIn: parent
                    readonly property real ratio: window.modelData.devicePixelRatio
                    height: Math.min(parent.height / 5, 200 / ratio)
                    width: height
                    source: "file:///usr/share/plymouth/themes/toren/logo.png"
                    sourceSize: Qt.size(height * ratio, height * ratio)
                    smooth: true
                }
            }
        }
    }
}
