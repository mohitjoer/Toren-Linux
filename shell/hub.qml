import QtQuick
import Quickshell
import Quickshell.Io
import "hub"

// Toren Settings entry point; the window is hub/HubWindow.qml. The file is at
// the shell root because a Quickshell configuration's root is the directory of
// its entry file, and `qs.*` only resolves from there. `session/toren-hub`
// starts it; `TOREN_HUB_PAGE` names the page to open on.
ShellRoot {
    HubWindow { id: win }

    // `toren-hub PAGE` hands the page over in the environment: Quickshell takes
    // no arguments of its own for a configuration.
    Component.onCompleted: {
        const page = Quickshell.env("TOREN_HUB_PAGE");
        if (page) win.hub.navigate(page);
    }

    // drive navigation from the CLI (`quickshell ipc -p .../hub.qml call nav open
    // <key>`): scripts jump straight to a section without a relaunch.
    IpcHandler {
        target: "nav"
        function open(section: string): void { win.hub.navigate(section); }
        function section(): string { return win.hub.section; }
    }

    // the daemon's `hub close` verb: same exit as the in-app dismissals (the
    // unsaved-restore then quit), so the lock releases and the next open starts
    // clean.
    IpcHandler {
        target: "hub"
        function close(): void { win.hub.requestQuit(); }
    }
}
