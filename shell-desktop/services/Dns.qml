pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Which DNS servers the PC uses. The Toren daemon (toren-shell) owns the
 * setting and keeps it in NetworkManager; this follows its `network` topic
 * and asks it for changes with `network.dnsSet`.
 */
Singleton {
    id: root

    property bool available: false
    property string provider: "dhcp" // dhcp, cloudflare, google, custom
    property var servers: []
    readonly property bool automatic: root.provider === "dhcp"
    readonly property string label: root.labelFor(root.provider)

    // The change being applied, and why the last one failed
    property string pendingProvider: ""
    readonly property bool busy: root.pendingProvider !== ""
    property string error: ""
    property int callId: 0

    readonly property string sockPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/toren-shell.sock"

    signal applied()

    function labelFor(provider: string): string {
        switch (provider) {
        case "cloudflare": return "Cloudflare";
        case "google": return "Google";
        case "custom": return Translation.tr("Custom");
        default: return Translation.tr("Automatic");
        }
    }

    function set(provider: string, servers: var): void {
        if (root.busy) return;
        root.error = "";
        root.pendingProvider = provider;
        root.callId++;
        ctl.request = "call network.dnsSet " + JSON.stringify({ id: root.callId, provider: provider, servers: servers ?? [] }) + "\n";
        timeout.restart();
        if (ctl.connected) ctl.send();
        else ctl.connected = true;
    }

    function finish(error: string): void {
        if (!root.busy) return;
        timeout.stop();
        ctl.request = "";
        root.pendingProvider = "";
        root.error = error;
        if (error === "") root.applied();
    }

    // One connection streams the state; a second write would end the stream,
    // so changes go over their own.
    Socket {
        id: sub
        path: root.sockPath
        connected: true
        parser: SplitParser {
            onRead: line => {
                try {
                    const dns = JSON.parse(line).dns;
                    if (!dns) return;
                    root.provider = dns.provider || "dhcp";
                    root.servers = dns.servers ?? [];
                    root.available = true;
                } catch (e) {
                    // A broken line keeps the last good state.
                }
            }
        }
        onConnectionStateChanged: {
            if (connected) {
                write("subscribe network\n");
                flush();
            } else {
                root.available = false;
                retry.restart();
            }
        }
    }

    Timer {
        id: retry
        interval: 2000
        onTriggered: if (!sub.connected) sub.connected = true
    }

    Socket {
        id: ctl
        property string request: ""
        path: root.sockPath
        parser: SplitParser {
            onRead: line => {
                try {
                    const reply = JSON.parse(line);
                    if (reply.id !== root.callId) return;
                    root.finish(reply.ok === true ? "" : (reply.error || Translation.tr("Could not change the DNS")));
                } catch (e) {
                }
            }
        }
        function send(): void {
            if (request === "") return;
            write(request);
            flush();
            request = "";
        }
        onConnectionStateChanged: if (connected) send()
    }

    Timer {
        id: timeout
        interval: 20000
        onTriggered: root.finish(Translation.tr("Could not change the DNS"))
    }
}
