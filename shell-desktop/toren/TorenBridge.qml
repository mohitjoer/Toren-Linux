import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions

// The Toren bridge. Toren's keybindings (session/hyprland/binds.conf) do not
// talk to a shell directly: they run `toren ipc call toren <function>`, and
// `toren ipc` delivers that to whichever desktop shell is running. In Toren's
// own shell the `toren` target is in shell.qml; when the desktop runs,
// this file answers the same twelve functions by driving the desktop's own
// surfaces, so every shortcut keeps working without one binding changing.
//
// The desktop opens most surfaces through GlobalStates flags, which are set here
// directly. The cheatsheet, the region selector's actions and the clipboard
// search live inside their modules and are reachable only through the desktop's
// own IPC targets, so those are called through `quickshell ipc` on this same
// config.
Item {
    id: bridge

    readonly property string configPath: FileUtils.trimFileProtocol(Quickshell.shellPath(""))

    function callSelf(target: string, fn: string): void {
        Quickshell.execDetached(["quickshell", "ipc", "--path", bridge.configPath, "call", target, fn]);
    }

    WindowSwitcher {
        id: windowSwitcher
    }
    WorkspaceSwitcher {
        id: workspaceSwitcher
    }

    // ── First login on this desktop ─────────────────────────────────────────
    // Once the desktop config has loaded: seed matugen and a palette from the
    // user's Toren wallpaper (toren/first-run.sh, which never overwrites), and
    // keep the bar on top and pin the dock with Toren's apps. The dock is set once per user,
    // remembered by a marker, so a user who turns it off keeps it off.
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/toren"
    property bool firstRunDone: false
    function firstRun(): void {
        if (bridge.firstRunDone || !Config.ready)
            return;
        bridge.firstRunDone = true;
        Quickshell.execDetached(["sh", bridge.configPath + "/toren/first-run.sh"]);
        dockMarker.running = true;
    }
    Connections {
        target: Config
        function onReadyChanged(): void { bridge.firstRun(); }
    }
    Component.onCompleted: {
        // A slim bar, like Ubuntu's and GNOME's: standard is 30 px. Every
        // bar size the desktop derives (barHeight, the reserved zone) follows it.
        Appearance.sizes.baseBarHeight = 30;
        bridge.firstRun();
    }

    // Corner radii follow the Rounded corners setting: see Appearance.rounding.
    Process {
        id: dockMarker
        command: ["sh", "-c", "m=\"$1/desktop-layout-8\"; [ -e \"$m\" ] && exit 1; mkdir -p \"$1\" && touch \"$m\"", "sh", bridge.stateDir]
        onExited: (code) => {
            if (code !== 0)
                return;
            // The bar stays on top.
            Config.options.bar.vertical = false;
            // Toren's square look: a plain rectangular bar, no
            // rounded screen corners, the digital desktop clock.
            Config.options.bar.cornerStyle = 2;
            Config.options.appearance.fakeScreenRounding = 0;
            Config.options.background.widgets.clock.enable = false;
            // A plain bar: no boxes behind its groups.
            Config.options.bar.borderless = true;
            // Volume and brightness are sliders in the control menu (the right
            // sidebar), not scrolling on the bar's corners.
            Config.options.sidebar.quickSliders.enable = true;
            // The left sidebar (AI chat, anime) is not part of Toren
            // (panelFamilies/DesktopFamily.qml); its features are off.
            Config.options.policies.ai = 0;
            Config.options.policies.weeb = 0;
            Config.options.dock.enable = true;
            // The island dock auto-hides (Settings > Interface > Dock).
            Config.options.dock.pinnedOnStartup = false;
            // Apps in their own colours.
            Config.options.dock.monochromeIcons = false;
            Config.options.dock.pinnedApps = ["com.mitchellh.ghostty", "toren-yazi", "brave-browser", "toren-store"];
        }
    }

    IpcHandler {
        target: "toren"

        // Super+Space (launcher) and `toren menu` (menu): the search is
        // its overview. Super+Escape and Super+N (quick): the quick
        // settings and notifications are its right sidebar.
        function togglePopover(name: string): void {
            switch (name) {
            case "calendar":
                GlobalStates.calendarOpen = !GlobalStates.calendarOpen;
                break;
            case "quick":
            case "sidebar":
                GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
                break;
            default:
                GlobalStates.overviewWindowsMode = false;
                GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
            }
        }

        // Super+Tab: every workspace as its live screen; each press moves to
        // the next one and letting go of Super goes there (Escape stays put).
        function toggleOverview(): void {
            workspaceSwitcher.toggle();
        }

        // Toren's desktops are blocks of workspaces: a
        // desktop step is a workspace step, the way the bar scrolls.
        function overviewDesktop(delta: int): void {
            HyprDispatch.run(delta >= 0 ? "workspace r+1" : "workspace r-1");
        }

        // Alt+Tab: the window grid; each step focuses, letting go of Alt hides it.
        function advanceSwitcher(): void {
            windowSwitcher.advance();
        }
        function reverseSwitcher(): void {
            windowSwitcher.reverse();
        }
        function closeSwitcher(): void {
            windowSwitcher.close();
        }

        function toggleCheatsheet(): void {
            bridge.callSelf("cheatsheet", "toggle");
        }

        function session(): void {
            sessionProc.running = true;
        }

        function ocr(): void {
            bridge.callSelf("region", "ocr");
        }

        function toggleScreenshot(): void {
            bridge.callSelf("region", "screenshot");
        }

        // Toren surfaces with a desktop counterpart open it; the rest (stash,
        // the visualizer) have none and do nothing in this desktop.
        function toggleSurface(name: string): void {
            switch (name) {
            case "overview":
                GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
                break;
            case "clipboard":
                GlobalStates.clipboardOpen = !GlobalStates.clipboardOpen;
                break;
            case "screenshot":
                bridge.callSelf("region", "screenshot");
                break;
            case "cheatsheet":
                bridge.callSelf("cheatsheet", "toggle");
                break;
            }
        }

        // Toren's settings live in GSettings; the desktop reads its own config
        // file and watches it, so there is nothing to reload here.
        function reloadSettings(): void {
        }
    }

    // The power button works over the lock screen too. That one is a program of its
    // own and no menu can show on it, so there the computer goes to sleep.
    Process {
        id: sessionProc
        command: ["toren-shell", "lock", "status"]
        stdout: StdioCollector { id: lockStatus }
        onExited: {
            if (lockStatus.text.trim() === "locked")
                Session.suspend();
            else
                GlobalStates.sessionOpen = !GlobalStates.sessionOpen;
        }
    }

    IpcHandler {
        target: "lifecycle"
        function ready(): bool {
            return true;
        }
    }
}
