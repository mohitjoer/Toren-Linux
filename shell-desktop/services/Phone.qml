pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The phone that is connected right now. toren-connect does the work; this
 * follows its list over its socket and passes on what the person clicks.
 */
Singleton {
    id: root

    property var devices: []
    readonly property var phone: root.devices.find(d => d.paired && d.connected.length > 0) ?? null
    readonly property bool here: root.phone !== null
    readonly property string sockPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/toren-connect.sock"

    function ring(): void {
        if (!root.here) return;
        ctl.request = JSON.stringify({ do: "ring", id: root.phone.id }) + "\n";
        if (ctl.connected) ctl.send();
        else ctl.connected = true;
    }

    Socket {
        id: sub
        path: root.sockPath
        connected: true
        parser: SplitParser {
            onRead: line => {
                try {
                    root.devices = JSON.parse(line).devices ?? [];
                } catch (e) {
                    // A broken line keeps the last good state.
                }
            }
        }
        onConnectionStateChanged: {
            if (connected) {
                write("{\"do\":\"watch\"}\n");
                flush();
            } else {
                root.devices = [];
            }
        }
    }

    // The service is off for most people: ask rarely.
    Timer {
        interval: 10000
        running: !sub.connected
        repeat: true
        onTriggered: sub.connected = true
    }

    Socket {
        id: ctl
        property string request: ""
        path: root.sockPath
        function send(): void {
            if (request === "") return;
            write(request);
            flush();
            request = "";
        }
        onConnectionStateChanged: if (connected) send()
    }
}
