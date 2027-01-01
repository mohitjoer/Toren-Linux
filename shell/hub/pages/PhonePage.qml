pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import ".."
import "../Singletons"

// Phone: pair a phone, see its battery, send it files. toren-connect does the
// work; this page listens to it over its socket and asks it to act. One JSON
// object per line each way.
Item {
    id: pg

    property var hub
    readonly property bool fullBleed: true

    readonly property string sock: (Quickshell.env("XDG_RUNTIME_DIR") || "") + "/toren-connect.sock"
    property bool installed: true
    property bool on: false           // the service is meant to run
    property bool blocked: false      // the firewall keeps phones out on Wi-Fi
    property var devices: []
    property string error: ""
    property string sending: ""       // the file on its way
    property string sendingTo: ""
    property real sent: 0
    property real size: 0
    property var queue: []
    property string pickFor: ""
    property string confirmForget: ""

    // the ones that are here come first
    readonly property var paired: devices.filter(d => d.paired).sort((a, b) => (b.connected.length > 0) - (a.connected.length > 0))
    readonly property var pairing: devices.filter(d => d.pairing)

    function ask(q) {
        pg.error = "";
        cmd.queued = JSON.stringify(q) + "\n";
        if (cmd.connected) cmd.flushQueued(); else cmd.connected = true;
    }
    function stateOf(d) {
        return I18n.tr("Connected over %1").arg(d.connected.map(r => r === "wifi" ? I18n.tr("Wi-Fi") : I18n.tr("Bluetooth")).join(" + "))
            + (d.signal || []).map(c => " · " + [c.name, c.kind].filter(t => t).join(" ") + " " + c.bars + "/4").join("");
    }
    function sendNext() {
        if (pg.sending !== "" || pg.queue.length === 0) return;
        var next = pg.queue[0];
        pg.queue = pg.queue.slice(1);
        pg.sending = next.path.split("/").pop();
        pg.sendingTo = next.id;
        pg.sent = 0;
        pg.size = 0;
        sizeOf.command = ["stat", "-Lc", "%s", "--", next.path];
        sizeOf.running = true;
        files.queued = JSON.stringify({ "do": "send", "id": next.id, "path": next.path }) + "\n";
        if (files.connected) files.flushQueued(); else files.connected = true;
    }
    function sendDone(error) {
        if (error) {
            pg.error = I18n.tr("%1 was not sent: %2").arg(pg.sending).arg(error);
            pg.queue = [];
        }
        pg.sending = "";
        pg.sendingTo = "";
        pg.sendNext();
    }

    Process {
        id: check
        running: true
        command: ["sh", "-c", "command -v toren-connect >/dev/null && echo installed; s=${XDG_CONFIG_HOME:-$HOME/.config}/service/toren-connect; [ -d \"$s\" ] && [ ! -e \"$s/down\" ] && echo on; true"]
        stdout: StdioCollector {
            onStreamFinished: {
                var words = text.trim().split("\n");
                pg.installed = words.indexOf("installed") >= 0;
                pg.on = words.indexOf("on") >= 0;
            }
        }
    }
    // The "down" file is runit's own way to say: do not start this. Off also means
    // that every phone is forgotten, so turning it on again makes a new app.
    Process {
        id: power
        property bool want: false
        command: ["sh", "-c", "s=${XDG_CONFIG_HOME:-$HOME/.config}/service/toren-connect; [ -d \"$s\" ] || { echo 'The phone service is missing. Update Toren, then try again.' >&2; exit 1; }; "
            + (want ? "rm -f \"$s/down\"; sv up \"$s\"" : "touch \"$s/down\"; toren-connect forget; r=$?; sv down \"$s\" && [ $r = 0 ]") + " >/dev/null"]
        stderr: StdioCollector { id: powerErr }
        onExited: code => {
            if (code !== 0) pg.error = powerErr.text.trim() || I18n.tr("That did not work.");
            check.running = true;
        }
    }
    Process {
        id: wall
        running: true
        command: ["toren", "firewall", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var v = JSON.parse(text);
                    pg.blocked = v.on && !v.services.some(s => s.id === "kdeconnect" && s.on);
                } catch (e) { pg.blocked = false; }
            }
        }
    }
    AdminTask {
        id: task
        onDone: { wall.running = true; pg.ask({ "do": "look" }); }
    }
    Process {
        id: sizeOf
        stdout: StdioCollector { onStreamFinished: pg.size = Number(text) || 0 }
    }

    // the list, again after every change
    Socket {
        id: watch
        path: pg.sock
        parser: SplitParser {
            onRead: line => {
                try { pg.devices = JSON.parse(line).devices || []; } catch (e) { }
            }
        }
        Component.onCompleted: connected = true
        onConnectionStateChanged: {
            if (connected) {
                write("{\"do\":\"watch\"}\n");
                flush();
                pg.ask({ "do": "look" });
            } else {
                pg.devices = [];
            }
        }
    }
    Timer {
        interval: 1500
        running: pg.visible && !watch.connected
        repeat: true
        onTriggered: watch.connected = true
    }
    component Line: Socket {
        property string queued: ""
        path: pg.sock
        function flushQueued() {
            if (queued.length === 0) return;
            write(queued);
            flush();
            queued = "";
        }
        onConnectionStateChanged: if (connected) flushQueued()
    }
    Line {
        id: cmd
        parser: SplitParser {
            onRead: line => {
                try { var v = JSON.parse(line); if (v.error) pg.error = v.error; } catch (e) { }
            }
        }
    }
    Line {
        id: files
        parser: SplitParser {
            onRead: line => {
                try {
                    var v = JSON.parse(line);
                    if (v.sent !== undefined) pg.sent = v.sent;
                    else pg.sendDone(v.error || "");
                } catch (e) { }
            }
        }
        onError: if (pg.sending !== "") pg.sendDone(I18n.tr("the phone service stopped"))
    }
    // a QR code works for as long as this stays connected
    Line {
        id: qr
        property var rows: []
        function start() {
            pg.error = "";
            queued = "{\"do\":\"invite\"}\n";
            connected = true;
        }
        function stop() {
            connected = false;
            rows = [];
        }
        parser: SplitParser {
            onRead: line => {
                try {
                    var v = JSON.parse(line);
                    if (v.rows) { qr.rows = v.rows; return; }
                    if (v.error) pg.error = I18n.tr("That code no longer works. Show a new one.");
                } catch (e) { }
                qr.stop();
            }
        }
        onError: qr.rows = []
    }
    // makes the app and hands it to a phone on the same network, for as long as
    // the code is on the screen
    Process {
        id: share
        property var rows: []
        property string error: ""
        property bool resting: false
        running: pg.visible && getApp.shown && watch.connected && !pg.blocked && error === "" && !resting
        command: ["toren-connect", "app", "--json"]
        stdout: SplitParser {
            onRead: line => {
                try { var v = JSON.parse(line); if (v.rows) share.rows = v.rows; } catch (e) { }
            }
        }
        stderr: StdioCollector { id: shareErr }
        onExited: (code, status) => {
            share.rows = [];
            if (code !== 0 && status === 0) share.error = shareErr.text.trim().replace(/^Error: /, "") || I18n.tr("That did not work.");
            // a phone uses it, or it was refused: the next phone needs a new one
            else if (code === 0) { getApp.asked = false; share.resting = true; rest.restart(); }
        }
    }
    Timer { id: rest; interval: 1500; onTriggered: share.resting = false }
    // a code as dark on white, always: cameras need it
    component Squares: Rectangle {
        id: squares
        property var rows: []
        property real room: 300
        readonly property int n: rows.length + 8
        readonly property int dot: n > 8 ? Math.max(3, Math.floor(Math.min(room, 300) / n)) : 0
        // each run of dark squares as one bar
        readonly property string outline: {
            var d = "";
            for (var y = 0; y < rows.length; y++) {
                var bars = /1+/g, m;
                while ((m = bars.exec(rows[y])) !== null) {
                    var w = m[0].length * dot;
                    d += "M" + (m.index + 4) * dot + " " + (y + 4) * dot + "h" + w + "v" + dot + "h-" + w + "z";
                }
            }
            return d || "M0 0";
        }
        width: n * dot; height: width
        color: "white"
        Shape {
            anchors.fill: parent
            ShapePath {
                strokeWidth: -1
                fillColor: "black"
                PathSvg { path: squares.outline }
            }
        }
    }
    onVisibleChanged: { share.error = ""; if (!visible) qr.stop(); }
    Timer { id: forgetTimer; interval: 5000; onTriggered: pg.confirmForget = "" }

    Column {
        id: head
        anchors {
            left: parent.left; right: parent.right; top: parent.top
            leftMargin: Tokens.s6; rightMargin: Tokens.s6; topMargin: Tokens.cards ? 0 : Tokens.s6
        }
        spacing: Tokens.s3

        Text {
            text: I18n.tr("Phone"); color: Tokens.ink
            font.family: Tokens.display; font.pixelSize: Tokens.fTitle; font.weight: Tokens.cards ? Font.DemiBold : Font.Normal
        }
        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("Your phone's notifications, calls, music and files on this computer, over Wi-Fi or Bluetooth.")
            color: Tokens.inkMuted; font.family: Tokens.ui
            font.pixelSize: Tokens.fBody; wrapMode: Text.WordWrap
        }
        Text {
            visible: text.length > 0
            width: Math.min(parent.width, 720)
            text: pg.error !== "" ? pg.error : task.error
            color: Tokens.alert; font.family: Tokens.ui
            font.pixelSize: Tokens.fSmall; wrapMode: Text.WordWrap
        }
    }

    Flickable {
        id: flick
        anchors {
            left: parent.left; right: parent.right
            top: head.bottom; bottom: parent.bottom
            leftMargin: Tokens.s6; rightMargin: Tokens.s6
            topMargin: Tokens.s5; bottomMargin: Tokens.s6
        }
        contentWidth: width
        contentHeight: Math.max(col.height + Tokens.s6, height)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
        WheelScroll { }

        Column {
            id: col
            width: flick.width - Tokens.s3
            spacing: Tokens.s5

            // ── a phone is pairing: the code, large, and the answer ──
            Repeater {
                model: pg.pairing
                Rectangle {
                    id: ring
                    required property var modelData
                    readonly property bool asks: modelData.pairing === "asks"
                    width: col.width
                    height: words.height + Tokens.s5 * 2
                    radius: Tokens.radius
                    color: Tokens.tint10
                    Rectangle { width: 3; height: parent.height; color: Tokens.sun }
                    Column {
                        id: words
                        anchors {
                            left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                            leftMargin: Tokens.s5; rightMargin: Tokens.s5
                        }
                        spacing: Tokens.s3
                        Text {
                            width: parent.width
                            text: ring.asks ? I18n.tr("%1 wants to pair").arg(ring.modelData.name) : I18n.tr("Now accept on %1").arg(ring.modelData.name)
                            color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fBody
                            elide: Text.ElideRight
                        }
                        Text {
                            text: ring.modelData.code
                            color: Tokens.sun; font.family: Tokens.mono
                            font.pixelSize: Tokens.fHero; font.letterSpacing: 4
                        }
                        Text {
                            width: parent.width
                            text: I18n.tr("Go on only if the phone shows this same code.")
                            color: Tokens.inkMuted; font.family: Tokens.ui
                            font.pixelSize: Tokens.fSmall; wrapMode: Text.WordWrap
                        }
                        Row {
                            visible: ring.asks
                            spacing: Tokens.s2
                            Btn {
                                primary: true
                                text: I18n.tr("Same code, pair")
                                onAct: pg.ask({ "do": "answer", "id": ring.modelData.id, "code": ring.modelData.code, "yes": true })
                            }
                            Btn {
                                text: I18n.tr("No")
                                onAct: pg.ask({ "do": "answer", "id": ring.modelData.id, "code": ring.modelData.code, "yes": false })
                            }
                        }
                    }
                }
            }

            // ── the service itself ──
            SettingCard {
                width: col.width
                title: I18n.tr("CONNECTION")
                collapsible: false

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    label: I18n.tr("Connect to phones")
                    desc: pg.installed ? (pg.paired.length > 0 ? I18n.tr("Turning this off forgets your phone. To connect again it needs a new app from here.") : I18n.tr("Turn this on to make an app for your phone. When this is off, phones cannot find this computer.")) : I18n.tr("Toren Connect is not installed. Update Toren, then open this page again.")
                    controlWidth: Tokens.px(60)
                    Sw {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        on: pg.on || watch.connected
                        enabled: pg.installed && !power.running
                        onToggled: v => { pg.error = ""; power.want = v; power.running = true; }
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    visible: pg.blocked
                    height: visible ? implicitHeight : 0
                    label: I18n.tr("The firewall keeps phones out")
                    desc: I18n.tr("Let in phones on your own network. Without this only Bluetooth works.")
                    controlWidth: wallBtn.width
                    Btn {
                        id: wallBtn
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: I18n.tr("Allow")
                        primary: true
                        armed: !task.busy
                        onAct: task.run(["pkexec", "toren", "firewall", "allow", "kdeconnect"])
                    }
                }
            }

            // ── paired phones ──
            Repeater {
                model: pg.paired
                SettingCard {
                    id: phone
                    required property var modelData
                    readonly property bool here: modelData.connected.length > 0
                    // an old phone beside the one in use needs no second set of options
                    readonly property bool full: here || pg.paired.length === 1
                    readonly property bool busy: pg.sendingTo === modelData.id
                    width: col.width
                    title: I18n.tr("YOUR PHONE")
                    collapsible: false

                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        label: phone.modelData.name
                        desc: phone.here ? pg.stateOf(phone.modelData) : phone.full ? I18n.tr("Not here right now. It connects by itself when it is near.") : I18n.tr("Not here right now. Its options show when it connects. If you do not use it any more, forget it.")
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        visible: phone.modelData.battery !== null
                        height: visible ? implicitHeight : 0
                        label: I18n.tr("Battery %1%").arg(phone.modelData.battery ? phone.modelData.battery.charge : 0)
                        desc: phone.modelData.battery && phone.modelData.battery.charging ? I18n.tr("Charging") : ""
                        footH: 8
                        Rectangle {
                            anchors.fill: parent
                            color: Tokens.tint10
                            Rectangle {
                                readonly property int charge: phone.modelData.battery ? phone.modelData.battery.charge : 0
                                width: parent.width * charge / 100
                                height: parent.height
                                color: charge <= 15 ? Tokens.alert : Tokens.sun
                            }
                        }
                    }
                    // what plays on the phone
                    Repeater {
                        model: (phone.modelData.players || []).filter(p => p.title)
                        SettingRow {
                            id: song
                            required property var modelData
                            anchors.left: parent.left; anchors.right: parent.right
                            divider: true
                            label: modelData.title
                            desc: [modelData.artist, modelData.player].filter(t => t).join(" · ")
                            controlWidth: buttons.width
                            function press(what) { pg.ask({ "do": "media", "id": phone.modelData.id, "player": modelData.player, "action": what }); }
                            Row {
                                id: buttons
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                spacing: Tokens.s2
                                Btn { text: I18n.tr("Previous"); armed: song.modelData.previous; onAct: song.press("Previous") }
                                Btn { text: song.modelData.playing ? I18n.tr("Pause") : I18n.tr("Play"); primary: true; onAct: song.press("PlayPause") }
                                Btn { text: I18n.tr("Next"); armed: song.modelData.next; onAct: song.press("Next") }
                            }
                        }
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        visible: phone.full
                        height: visible ? implicitHeight : 0
                        label: phone.busy ? I18n.tr("Sending %1").arg(pg.sending) : I18n.tr("Send a file")
                        desc: phone.busy ? "" : I18n.tr("Files from the phone go to your Downloads folder.")
                        value: phone.busy && pg.size > 0 ? Math.floor(100 * pg.sent / pg.size) + "%" : ""
                        controlWidth: sendBtn.width
                        Btn {
                            id: sendBtn
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            text: I18n.tr("Choose")
                            armed: phone.here
                            onAct: { pg.pickFor = phone.modelData.id; pick.open(); }
                        }
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        visible: phone.full
                        height: visible ? implicitHeight : 0
                        label: I18n.tr("Find my phone")
                        desc: I18n.tr("It rings loudly, even on silent.")
                        controlWidth: ringBtn.width
                        Btn {
                            id: ringBtn
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            text: I18n.tr("Ring")
                            armed: phone.here
                            onAct: pg.ask({ "do": "ring", "id": phone.modelData.id })
                        }
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        visible: phone.full
                        height: visible ? implicitHeight : 0
                        label: I18n.tr("Show the phone's notifications")
                        desc: I18n.tr("Answer messages from here. Dismiss one and it goes away on the phone too.")
                        controlWidth: Tokens.px(60)
                        Sw {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            on: phone.modelData.notifications === true
                            onToggled: v => pg.ask({ "do": "allow", "id": phone.modelData.id, "what": "notifications", "on": v })
                        }
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        visible: phone.full
                        height: visible ? implicitHeight : 0
                        label: I18n.tr("Calls")
                        desc: I18n.tr("Shows who calls, and pauses the music until the call is over.")
                        controlWidth: Tokens.px(60)
                        Sw {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            on: phone.modelData.calls === true
                            onToggled: v => pg.ask({ "do": "allow", "id": phone.modelData.id, "what": "calls", "on": v })
                        }
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        visible: phone.full
                        height: visible ? implicitHeight : 0
                        label: I18n.tr("Music and volume")
                        desc: I18n.tr("The phone can control the music and the volume here, and you can control the phone's.")
                        controlWidth: Tokens.px(60)
                        Sw {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            on: phone.modelData.media === true
                            onToggled: v => pg.ask({ "do": "allow", "id": phone.modelData.id, "what": "media", "on": v })
                        }
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        visible: phone.full
                        height: visible ? implicitHeight : 0
                        label: I18n.tr("Slideshow remote")
                        desc: I18n.tr("The phone can press Page Down and Page Up in the active window. No other key.")
                        controlWidth: Tokens.px(60)
                        Sw {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            on: phone.modelData.slides === true
                            onToggled: v => pg.ask({ "do": "allow", "id": phone.modelData.id, "what": "slides", "on": v })
                        }
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        // an older service does not know it
                        visible: phone.full && phone.modelData.screen !== undefined
                        height: visible ? implicitHeight : 0
                        label: I18n.tr("Second screen")
                        desc: I18n.tr("The device can be one more screen, from its Toren Connect app.")
                        controlWidth: Tokens.px(60)
                        Sw {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            on: phone.modelData.screen === true
                            onToggled: v => pg.ask({ "do": "allow", "id": phone.modelData.id, "what": "screen", "on": v })
                        }
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        visible: phone.full && phone.modelData.touch !== undefined && phone.modelData.screen === true
                        height: visible ? implicitHeight : 0
                        label: I18n.tr("Touch the second screen")
                        desc: I18n.tr("Whoever holds the device can click, scroll and drag on that screen, and so start programs. It cannot type.")
                        controlWidth: Tokens.px(60)
                        Sw {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            on: phone.modelData.touch === true
                            onToggled: v => pg.ask({ "do": "allow", "id": phone.modelData.id, "what": "touch", "on": v })
                        }
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        visible: phone.full
                        height: visible ? implicitHeight : 0
                        label: I18n.tr("Share the clipboard")
                        desc: I18n.tr("Text you copy here goes to the phone. From the phone, tap Send clipboard in the app.")
                        controlWidth: Tokens.px(60)
                        Sw {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            on: phone.modelData.clipboard === true
                            onToggled: v => pg.ask({ "do": "allow", "id": phone.modelData.id, "what": "clipboard", "on": v })
                        }
                    }
                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: true
                        label: I18n.tr("Forget this phone")
                        desc: I18n.tr("The app on it stops working. To connect again it needs a new one from here.")
                        controlWidth: forgetBtn.width
                        Btn {
                            id: forgetBtn
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            text: pg.confirmForget === phone.modelData.id ? I18n.tr("Forget it") : I18n.tr("Forget")
                            primary: pg.confirmForget === phone.modelData.id
                            onAct: {
                                if (pg.confirmForget === phone.modelData.id) {
                                    pg.confirmForget = "";
                                    pg.ask({ "do": "unpair", "id": phone.modelData.id });
                                } else {
                                    pg.confirmForget = phone.modelData.id;
                                    forgetTimer.restart();
                                }
                            }
                        }
                    }
                }
            }

            // ── an app that this computer makes, for one phone ──
            SettingCard {
                id: getApp
                visible: watch.connected
                property bool asked: false
                // not beside the iPhone's code: a camera would find either one
                readonly property bool shown: (asked || pg.paired.length === 0) && qr.rows.length === 0
                width: col.width
                title: I18n.tr("GET THE APP")
                collapsible: false

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    label: I18n.tr("An app of your own")
                    desc: !getApp.shown ? I18n.tr("This computer makes an app for one phone. It works with no other computer.")
                        : pg.blocked ? I18n.tr("The firewall keeps phones out. Allow them above first.")
                        : share.error !== "" ? I18n.tr("The app could not be made: %1").arg(share.error)
                        : share.rows.length === 0 ? I18n.tr("Making the app…")
                        : I18n.tr("Scan this with the phone's camera and install the app. This computer made it for itself: it works with one phone, and with no other computer. Both have to be on the same Wi-Fi.")
                    controlWidth: appBtn.width
                    Btn {
                        id: appBtn
                        visible: pg.paired.length > 0 || qr.rows.length > 0 || share.error !== ""
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: share.error !== "" ? I18n.tr("Try again") : getApp.shown ? I18n.tr("Hide") : I18n.tr("Make an app")
                        onAct: {
                            getApp.asked = share.error !== "" || !getApp.shown;
                            share.error = "";
                            if (getApp.asked) qr.stop();
                        }
                    }
                }
                // this one download is not encrypted: the phone has no key of ours yet
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    visible: getApp.shown && share.rows.length > 0
                    height: visible ? implicitHeight : 0
                    label: I18n.tr("Warning: only on your own network")
                    desc: I18n.tr("Install the app on your home Wi-Fi or your phone's hotspot. Never on public or shared Wi-Fi: somebody there could swap the app for a fake one.")
                }
                Item {
                    anchors.left: parent.left; anchors.right: parent.right
                    visible: getApp.shown && share.rows.length > 0
                    height: visible ? appCode.height + Tokens.s5 * 2 : 0
                    Squares {
                        id: appCode
                        anchors.centerIn: parent
                        rows: share.rows
                        room: 210
                        Accessible.role: Accessible.Graphic
                        Accessible.name: I18n.tr("Code for the phone app")
                    }
                }
            }

            // ── an iPhone takes no app from here: it scans a code instead ──
            SettingCard {
                width: col.width
                visible: watch.connected
                title: I18n.tr("IPHONE")
                collapsible: false

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    label: I18n.tr("Scan a code")
                    desc: qr.rows.length > 0
                        ? I18n.tr("Scan this with the phone's camera. It works once, for 10 minutes. Do not share it.")
                        : I18n.tr("Connects an iPhone that has Toren Connect. The code works once.")
                    controlWidth: qrBtn.width
                    Btn {
                        id: qrBtn
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: qr.rows.length > 0 ? I18n.tr("Hide") : I18n.tr("Show code")
                        onAct: qr.rows.length > 0 ? qr.stop() : qr.start()
                    }
                }
                Item {
                    anchors.left: parent.left; anchors.right: parent.right
                    visible: qr.rows.length > 0
                    height: visible ? paper.height + Tokens.s5 * 2 : 0
                    Squares { id: paper; anchors.centerIn: parent; rows: qr.rows; room: parent.width - Tokens.s5 * 2 }
                }
            }
        }
    }

    PickFile {
        id: pick
        title: I18n.tr("Choose a file to send")
        startFolder: "file://" + pick.home
        fileFilters: ["*"]
        onCanceled: pick.active = false
        onPicked: path => {
            pick.active = false;
            pg.queue = pg.queue.concat([{ "id": pg.pickFor, "path": path }]);
            pg.sendNext();
        }
    }
}
