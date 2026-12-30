pragma Singleton
pragma ComponentBehavior: Bound

// Took many bits from https://github.com/caelestia-dots/shell (GPLv3)

import Quickshell
import Quickshell.Io
import QtQuick
import qs.services.network

/**
 * Network service with nmcli.
 */
Singleton {
    id: root

    property bool wifi: true
    property bool ethernet: false

    property bool wifiEnabled: false
    property bool wifiScanning: false
    property bool wifiConnecting: connectProc.running || loginProc.running
    property WifiAccessPoint wifiConnectTarget
    readonly property list<WifiAccessPoint> wifiNetworks: []
    readonly property WifiAccessPoint active: wifiNetworks.find(n => n.active) ?? null
    readonly property list<var> friendlyWifiNetworks: [...wifiNetworks].sort((a, b) => {
        if (a.active && !b.active)
            return -1;
        if (!a.active && b.active)
            return 1;
        return b.strength - a.strength;
    })
    property string wifiStatus: "disconnected"

    // Networks this computer has joined before: SSID -> { uuid, keyMgmt }.
    property var savedNetworks: ({})
    // The one network whose password is on screen. The password and its QR code
    // are held only while it is.
    property string sharedSsid: ""
    property string sharedPassword: ""
    property string sharedQr: ""
    property bool sharedFailed: false

    property string networkName: ""
    property int networkStrength
    property string materialSymbol: root.ethernet
        ? "lan"
        : (root.wifiEnabled && root.wifiStatus === "connected")
            ? (
                (root.active?.strength ?? 0) > 83 ? "signal_wifi_4_bar" :
                (root.active?.strength ?? 0) > 67 ? "network_wifi" :
                (root.active?.strength ?? 0) > 50 ? "network_wifi_3_bar" :
                (root.active?.strength ?? 0) > 33 ? "network_wifi_2_bar" :
                (root.active?.strength ?? 0) > 17 ? "network_wifi_1_bar" :
                "signal_wifi_0_bar"
            )
            : (root.wifiStatus === "connecting")
                ? "signal_wifi_statusbar_not_connected"
                : (root.wifiStatus === "disconnected")
                    ? "wifi_find"
                    : (root.wifiStatus === "disabled")
                        ? "signal_wifi_off"
                        : "signal_wifi_bad"

    // Control
    function enableWifi(enabled = true): void {
        const cmd = enabled ? "on" : "off";
        enableWifiProc.exec(["nmcli", "radio", "wifi", cmd]);
    }

    function toggleWifi(): void {
        enableWifi(!wifiEnabled);
    }

    function rescanWifi(): void {
        wifiScanning = true;
        rescanProcess.running = true;
    }

    function connectToWifiNetwork(accessPoint: WifiAccessPoint): void {
        accessPoint.askingPassword = false;
        accessPoint.loginError = "";
        // nmcli cannot join these by name: they need a username first.
        if (accessPoint.isEnterprise && !accessPoint.active && !isSaved(accessPoint.ssid)) {
            accessPoint.askingPassword = true;
            return;
        }
        root.wifiConnectTarget = accessPoint;
        // We use this instead of `nmcli connection up SSID` because this also creates a connection profile
        connectProc.exec(["nmcli", "dev", "wifi", "connect", accessPoint.ssid])

    }

    function isSaved(ssid: string): bool {
        return savedNetworks[ssid] !== undefined;
    }

    // Only a password everyone shares can be passed on: not a company login.
    function canShare(ssid: string): bool {
        return ["wpa-psk", "sae"].includes(savedNetworks[ssid]?.keyMgmt);
    }

    function sharePassword(ssid: string): void {
        stopSharing();
        if (!canShare(ssid)) return;
        sharedSsid = ssid;
        passwordProc.exec(["nmcli", "-s", "-e", "no", "-g", "connection.uuid,802-11-wireless-security.psk", "connection", "show", "uuid", savedNetworks[ssid].uuid]);
    }

    function stopSharing(): void {
        passwordProc.running = false;
        qrProc.running = false;
        sharedSsid = "";
        sharedPassword = "";
        sharedQr = "";
        sharedFailed = false;
    }

    // What phone cameras read; these characters carry meaning in it.
    function wifiCode(ssid: string, password: string): string {
        const esc = s => s.replace(/([\\;,:"])/g, "\\$1");
        return `WIFI:T:WPA;S:${esc(ssid)};P:${esc(password)};;`;
    }

    // wl-copy's --sensitive keeps it out of the clipboard history.
    function copySharedPassword(): void {
        copyProc.running = false;
        copyProc.stdinEnabled = true;
        copyProc.running = true;
    }

    function disconnectWifiNetwork(): void {
        if (active) disconnectProc.exec(["nmcli", "connection", "down", active.ssid]);
    }

    function openPublicWifiPortal() {
        Quickshell.execDetached(["xdg-open", "https://nmcheck.gnome.org/"]) // From some StackExchange thread, seems to work
    }

    // method is peap or ttls; server is the name the network must prove it has.
    function signIn(network: WifiAccessPoint, username: string, password: string, method: string, server: string): void {
        if (loginProc.running || username.trim() === "" || password === "") return;
        network.askingPassword = false;
        network.loginError = "";
        root.wifiConnectTarget = network;
        loginProc.target = network;
        loginProc.password = password;
        loginProc.stdinEnabled = true;
        loginProc.exec(["toren-wifi-login", network.ssid, username.trim(), method, server.trim()]);
    }

    function changePassword(network: WifiAccessPoint, password: string): void {
        network.askingPassword = false;
        changePasswordProc.exec({
            "environment": {
                "PASSWORD": password,
                "SSID": network.ssid
            },
            "command": ["bash", "-c", 'nmcli connection modify "$SSID" wifi-sec.psk "$PASSWORD"']
        })
    }

    Process {
        id: enableWifiProc
    }

    Process {
        id: savedProc
        running: true
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        command: ["sh", "-c", `nmcli -t -f UUID,TYPE connection show | sed -n 's/:802-11-wireless$//p' | while read -r u; do echo "$u"; nmcli -e no -g 802-11-wireless.ssid connection show uuid "$u"; echo "$(nmcli -g 802-11-wireless-security.key-mgmt connection show uuid "$u")"; done`]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                const saved = {};
                for (let i = 0; i + 2 < lines.length; i += 3)
                    saved[lines[i + 1]] = { uuid: lines[i], keyMgmt: lines[i + 2] };
                root.savedNetworks = saved;
            }
        }
    }

    Process {
        id: passwordProc
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.sharedSsid === "") return;
                const [uuid, password] = text.split("\n");
                // An answer about another network came late.
                if (uuid && uuid !== root.savedNetworks[root.sharedSsid]?.uuid) return;
                root.sharedPassword = password ?? "";
                root.sharedFailed = root.sharedPassword === "";
                if (root.sharedFailed) return;
                qrProc.ssid = root.sharedSsid;
                qrProc.stdinEnabled = true;
                qrProc.running = true;
            }
        }
    }

    // The password goes in on stdin: anyone can read a command line.
    Process {
        id: qrProc
        property string ssid
        command: ["sh", "-c", "command -v qrencode >/dev/null && qrencode -t PNG -s 8 -m 2 -o - | base64 -w0"]
        onStarted: {
            write(root.wifiCode(root.sharedSsid, root.sharedPassword));
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.sharedSsid !== "" && root.sharedSsid === qrProc.ssid && text.length > 0)
                    root.sharedQr = "data:image/png;base64," + text;
            }
        }
    }

    Process {
        id: copyProc
        command: ["wl-copy", "--sensitive"]
        onStarted: {
            write(root.sharedPassword);
            stdinEnabled = false;
        }
    }

    Process {
        id: connectProc
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        stdout: SplitParser {
            onRead: line => {
                // print(line)
                getNetworks.running = true
            }
        }
        stderr: SplitParser {
            onRead: line => {
                // print("err:", line)
                if (line.includes("Secrets were required") && root.wifiConnectTarget) {
                    root.wifiConnectTarget.askingPassword = true
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (root.wifiConnectTarget)
                root.wifiConnectTarget.askingPassword = (exitCode !== 0)
            root.wifiConnectTarget = null
        }
    }

    Process {
        id: loginProc
        property WifiAccessPoint target
        property string password
        onStarted: {
            write(password + "\n");
            password = "";
            stdinEnabled = false;
        }
        onExited: exitCode => {
            if (target && exitCode !== 0) {
                target.loginError = exitCode === 2 ? Translation.tr("The username or password was refused") : Translation.tr("Could not connect to this network");
                target.askingPassword = true;
            }
            target = null;
            root.wifiConnectTarget = null;
            root.update();
            getNetworks.running = true;
        }
    }

    Process {
        id: disconnectProc
        stdout: SplitParser {
            onRead: getNetworks.running = true
        }
    }

    Process {
        id: changePasswordProc
        onExited: { // Re-attempt connection after changing password
            connectProc.running = false
            connectProc.running = true
        }
    }

    Process {
        id: rescanProcess
        command: ["nmcli", "dev", "wifi", "list", "--rescan", "yes"]
        // also when it failed or found nothing, or the panel would search for ever
        onExited: {
            wifiScanning = false;
            getNetworks.running = true;
        }
    }

    // Status update
    function update() {
        updateConnectionType.startCheck();
        wifiStatusProcess.running = true
        savedProc.running = true;
        updateNetworkName.running = true;
        updateNetworkStrength.running = true;
        getNetworks.running = true; // the bar's icon shows the strength from this list
    }

    Process {
        id: subscriber
        running: true
        command: ["nmcli", "monitor"]
        stdout: SplitParser {
            onRead: root.update()
        }
    }

    Process {
        id: updateConnectionType
        property string buffer
        command: ["sh", "-c", "nmcli -t -f TYPE,STATE d status && nmcli -t -f CONNECTIVITY g"]
        running: true
        function startCheck() {
            buffer = "";
            updateConnectionType.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                updateConnectionType.buffer += data + "\n";
            }
        }
        onExited: (exitCode, exitStatus) => {
            const lines = updateConnectionType.buffer.trim().split('\n');
            const connectivity = lines.pop() // none, limited, full
            let hasEthernet = false;
            let hasWifi = false;
            let wifiStatus = "disconnected";
            lines.forEach(line => {
                if (line.includes("ethernet") && line.includes(":connected"))
                    hasEthernet = true;
                else if (line.includes("wifi:")) {
                    if (line.includes("disconnected")) {
                        wifiStatus = "disconnected"
                    }
                    else if (line.includes("connected")) {
                        hasWifi = true;
                        wifiStatus = "connected"

                        if (connectivity === "limited") {
                            hasWifi = false;
                            wifiStatus = "limited"
                        }
                    }
                    else if (line.includes("connecting")) {
                        wifiStatus = "connecting"
                    }
                    else if (line.includes("unavailable")) {
                        wifiStatus = "disabled"
                    }
                }
            });
            root.wifiStatus = wifiStatus;
            root.ethernet = hasEthernet;
            root.wifi = hasWifi;
        }
    }

    Process {
        id: updateNetworkName
        command: ["sh", "-c", "nmcli -t -f NAME c show --active | head -1"]
        running: true
        stdout: SplitParser {
            onRead: data => {
                root.networkName = data;
            }
        }
    }

    Process {
        id: updateNetworkStrength
        running: true
        command: ["sh", "-c", "nmcli -f IN-USE,SIGNAL,SSID device wifi list --rescan no | awk '/^\\*/{if (NR!=1) {print $2}}'"]
        stdout: SplitParser {
            onRead: data => {
                root.networkStrength = parseInt(data);
            }
        }
    }

    Process {
        id: wifiStatusProcess
        command: ["nmcli", "radio", "wifi"]
        Component.onCompleted: running = true
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        stdout: StdioCollector {
            onStreamFinished: {
                root.wifiEnabled = text.trim() === "enabled";
            }
        }
    }

    Process {
        id: getNetworks
        running: true
        // Without a scan of its own: this runs on every network event.
        command: ["nmcli", "-g", "ACTIVE,SIGNAL,FREQ,SSID,BSSID,SECURITY", "d", "w", "list", "--rescan", "no"]
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        stdout: StdioCollector {
            onStreamFinished: {
                const PLACEHOLDER = "STRINGWHICHHOPEFULLYWONTBEUSED";
                const rep = new RegExp("\\\\:", "g");
                const rep2 = new RegExp(PLACEHOLDER, "g");

                const allNetworks = text.trim().split("\n").map(n => {
                    const net = n.replace(rep, PLACEHOLDER).split(":");
                    return {
                        active: net[0] === "yes",
                        strength: parseInt(net[1]),
                        frequency: parseInt(net[2]),
                        ssid: net[3],
                        bssid: net[4]?.replace(rep2, ":") ?? "",
                        security: net[5] || ""
                    };
                }).filter(n => n.ssid && n.ssid.length > 0);

                // Group networks by SSID and prioritize connected ones
                const networkMap = new Map();
                for (const network of allNetworks) {
                    const existing = networkMap.get(network.ssid);
                    if (!existing) {
                        networkMap.set(network.ssid, network);
                    } else {
                        // Prioritize active/connected networks
                        if (network.active && !existing.active) {
                            networkMap.set(network.ssid, network);
                        } else if (!network.active && !existing.active) {
                            // If both are inactive, keep the one with better signal
                            if (network.strength > existing.strength) {
                                networkMap.set(network.ssid, network);
                            }
                        }
                        // If existing is active and new is not, keep existing
                    }
                }

                const wifiNetworks = Array.from(networkMap.values());

                const rNetworks = root.wifiNetworks;

                const destroyed = rNetworks.filter(rn => !wifiNetworks.find(n => n.frequency === rn.frequency && n.ssid === rn.ssid && n.bssid === rn.bssid));
                for (const network of destroyed)
                    rNetworks.splice(rNetworks.indexOf(network), 1).forEach(n => n.destroy());

                for (const network of wifiNetworks) {
                    const match = rNetworks.find(n => n.frequency === network.frequency && n.ssid === network.ssid && n.bssid === network.bssid);
                    if (match) {
                        match.lastIpcObject = network;
                    } else {
                        rNetworks.push(apComp.createObject(root, {
                            lastIpcObject: network
                        }));
                    }
                }
            }
        }
    }

    Component {
        id: apComp

        WifiAccessPoint {}
    }
}
