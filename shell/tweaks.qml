//@ pragma AppId toren-tweaks
import QtQuick
import Quickshell
import Quickshell.Io
import "hub"

// Toren Tweaks entry point: how the desktop looks, its windows and its shortcuts,
// in an app of its own. It is Toren Settings' window with other pages
// (hub/Hub.qml, `app`).
// `toren-shell hub open appearance` starts it; `TOREN_HUB_PAGE` may name a
// setting to open on, as "appearance:KEY".
ShellRoot {
    HubWindow {
        id: win
        app: "tweaks"
        name: "Toren Tweaks"
    }

    Component.onCompleted: {
        const page = Quickshell.env("TOREN_HUB_PAGE");
        if (page) win.hub.navigate(page);
    }

    // the same verbs as hub.qml, for the daemon's `hub open`
    IpcHandler {
        target: "nav"
        function open(section: string): void { win.hub.navigate(section); }
        function section(): string { return win.hub.section; }
    }
    IpcHandler {
        target: "hub"
        function close(): void { win.hub.requestQuit(); }
    }
}
