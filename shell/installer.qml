import QtQuick
import Quickshell
import "installer"

// Toren interactive GUI installer. A normal floating window matched by Hyprland
// window rules on its title ("Toren Linux Installer"), hosted at the shell root
// so qs.* imports resolve cleanly.
ShellRoot {
    FloatingWindow {
        id: win
        title: "Toren Linux Installer"

        readonly property int fitW: win.screen ? Math.min(1140, win.screen.width - 24) : 1140
        readonly property int fitH: win.screen ? Math.min(720, win.screen.height - 56) : 720
        readonly property bool cramped: win.fitW < 1140 || win.fitH < 720
        minimumSize: Qt.size(Math.min(820, win.fitW), Math.min(560, win.fitH))
        maximumSize: win.cramped ? Qt.size(win.fitW, win.fitH) : Qt.size(16777215, 16777215)
        // Closing it would stop the installer half-way and leave the drive unusable,
        // so while it works the window comes straight back.
        onClosed: {
            if (!installer.installing) { Qt.quit(); return; }
            win.visible = false;
            back.start();
        }
        Timer { id: back; interval: 150; onTriggered: win.visible = true }

        Installer {
            id: installer
            anchors.fill: parent
        }
    }
}
