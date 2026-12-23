pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Everything copied, newest first. The history lives in the toren-shell daemon:
 * `subscribe clipboard` streams the whole list on every change, and actions go
 * back over a second connection. An entry is
 * { id, kind: "text"|"image"|"binary", mime, size, preview, thumb, thumbW, thumbH, starred, ts }.
 */
Singleton {
    id: root

    property var entries: []
    readonly property var byId: {
        const map = {};
        for (const entry of root.entries)
            map[entry.id] = entry;
        return map;
    }
    readonly property bool connected: feed.connected
    readonly property string sockPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/toren-shell.sock"

    function copy(id: int): void { control.call("clipboard.copy", { entry: id }); }
    function remove(id: int): void { control.call("clipboard.delete", { entry: id }); }
    function pin(id: int, pinned: bool): void { control.call("clipboard.star", { entry: id, starred: pinned }); }
    // Pinned entries stay.
    function clear(): void { control.call("clipboard.clear", {}); }

    // Copy, then press Shift+Insert in the window that gets the focus back. The
    // daemon answers once the selection is set, so the reply starts the paste.
    function paste(id: int): void {
        control.pasteOnReply = true;
        root.copy(id);
    }

    Timer {
        id: pasteTimer
        interval: 150
        onTriggered: Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.send_shortcut({ mods = "SHIFT", key = "Insert", window = "activewindow" })'])
    }

    Socket {
        id: feed
        path: root.sockPath
        parser: SplitParser {
            onRead: line => {
                try {
                    root.entries = JSON.parse(line).entries ?? [];
                } catch (e) {
                    console.warn("[ClipboardHistory] unreadable frame:", e);
                }
            }
        }
        Component.onCompleted: connected = true
        onConnectionStateChanged: {
            if (connected) {
                write("subscribe clipboard\n");
                flush();
            } else {
                retry.restart();
            }
        }
        onError: retry.restart()
    }

    Timer {
        id: retry
        interval: 2000
        onTriggered: if (!feed.connected) feed.connected = true
    }

    Socket {
        id: control
        path: root.sockPath
        property string queued: ""
        property bool pasteOnReply: false

        function call(method: string, args: var): void {
            queued += `call ${method} ${JSON.stringify(args)}\n`;
            if (connected)
                send();
            else
                connected = true;
        }
        function send(): void {
            if (queued === "")
                return;
            write(queued);
            flush();
            queued = "";
        }

        parser: SplitParser {
            onRead: line => {
                if (!control.pasteOnReply)
                    return;
                control.pasteOnReply = false;
                if (!line.includes('"error"'))
                    pasteTimer.restart();
            }
        }
        onConnectionStateChanged: if (connected) send()
        onError: {
            queued = "";
            pasteOnReply = false;
        }
    }
}
