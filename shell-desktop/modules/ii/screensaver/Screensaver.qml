import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

/**
 * The screensaver: a black curtain over everything, with the screen and
 * keyboard lights turned down for as long as it is up. hypridle and Super+F12
 * start it through toren-cmd-screensaver. On a locked screen the lock surface
 * draws the curtain (LockScreen.qml); this draws it over an unlocked desktop.
 * The separate lock, session/toren-lock, draws its own over itself and calls
 * dismiss here when it ends.
 */
Scope {
    id: root

    // Kept until the curtain ends, also when the lock takes over meanwhile:
    // closing it then would show the desktop for a moment.
    property bool overDesktop: false

    Connections {
        target: GlobalStates
        function onScreensaverOpenChanged() {
            root.overDesktop = GlobalStates.screensaverOpen && !GlobalStates.screenLocked;
            if (GlobalStates.screensaverOpen)
                lights.running = true;
            else
                lights.stdinEnabled = false; // it puts the lights back and exits
        }
        function onScreenLockedChanged() {
            // Unlocked by a fingerprint or a security key: nothing left to cover.
            if (!GlobalStates.screenLocked)
                GlobalStates.screensaverOpen = false;
        }
    }

    // Holds the lights down until its input closes, which also happens if the
    // shell dies.
    Process {
        id: lights
        command: ["sh", FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/screensaver/lights.sh"))]
        stdinEnabled: true
        onExited: {
            lights.stdinEnabled = true;
            if (GlobalStates.screensaverOpen)
                lights.running = true;
        }
    }

    Variants {
        model: root.overDesktop ? Quickshell.screens : []

        PanelWindow {
            required property var modelData
            screen: modelData
            color: "black"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:screensaver"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: GlobalStates.screenLocked ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            ScreensaverCurtain {
                anchors.fill: parent
                onDismissed: GlobalStates.screensaverOpen = false
            }
        }
    }

    IpcHandler {
        target: "screensaver"

        // Not "show", which `quickshell ipc` takes as its own subcommand. The
        // answer tells the caller that a desktop with a screensaver heard it.
        function start(): string {
            GlobalStates.screensaverOpen = true;
            return "started";
        }
        function dismiss(): void {
            GlobalStates.screensaverOpen = false;
        }
        // The separate lock (session/toren-lock) asks when it comes up, to
        // carry on with the screensaver on top of itself.
        function state(): string {
            return GlobalStates.screensaverOpen ? "on" : "off";
        }
    }
}
