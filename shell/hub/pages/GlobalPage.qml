import QtQuick
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import ".."
import "../schema/PageRows.js" as PageRows

// General: the everyday settings. The wallpaper, the time zone, where
// notifications show, the microphone, volume limits, the battery, input and search. All but the time zone are
// the desktop's own settings (DesktopStore.qml). Everything applies at once.
Item {
    id: pg
    property var hub

    readonly property string pTitle: I18n.tr("General")
    readonly property string pEyebrow: I18n.tr("DESKTOP")
    readonly property string pBlurb: I18n.tr("The wallpaper, time zone, notifications, sound, battery, input and search. Changes apply at once.")
    function focusKey(k) {
        // these cards are not rows; search finds them by these names
        if (k === "batteryCard") sp.tab = "Battery";
        else if (k === "micCard") sp.tab = "Alerts & sound";
        else sp.focusKey(k);
    }

    // the live system time zone, read via timedatectl and injected into the
    // timezone row; refreshed after an apply.
    property string currentTimezone: ""
    property string tzError: ""
    readonly property var schema: PageRows.general.map(function (r) {
        if (r.key === "timezone") return Object.assign({}, r, { tzCurrent: pg.currentTimezone, error: pg.tzError });
        if (r.key === "toren.chargeLimit" && pg.hub) return Object.assign({}, r, { error: pg.hub.desktop.chargeError });
        return r;
    })

    function readTz() { tzRead.running = false; tzRead.running = true; }
    function applyTimezone(z) {
        if (!z) return;
        tzApply.command = ["sh", "-c", "timedatectl set-timezone \"$1\" 2>/dev/null || pkexec sh -c 'ln -sf \"/usr/share/zoneinfo/$1\" /etc/localtime && printf %s \"$1\" >/etc/timezone' sh \"$1\"", "sh", z];
        pg.tzError = "";
        tzApply.running = false;
        tzApply.running = true;
        tzMap.close();
    }
    // After the zone lands, refresh the shown value and restart the shell: a
    // long-running process caches its zone (glibc and the QML engine never
    // re-read /etc/localtime), so the bar, lockscreen and dashboard clocks only
    // pick up the change on a fresh process. The Hub runs as its own process, so
    // this does not close Settings.
    function applyDone() {
        pg.readTz();
        shellRestart.running = false;
        shellRestart.running = true;
    }
    Process {
        id: tzRead
        command: ["sh", "-c", "timedatectl show -p Timezone --value 2>/dev/null || (readlink /etc/localtime 2>/dev/null | sed -e 's|.*/usr/share/zoneinfo/||' -e 's|.*/zoneinfo/||') || cat /etc/timezone 2>/dev/null || true"]
        stdout: StdioCollector { onStreamFinished: pg.currentTimezone = ("" + text).trim() }
    }
    Process {
        id: shellRestart
        // toren-shell reload restarts the quickshell user service (sv restart)
        command: ["sh", "-c", "toren-shell reload 2>/dev/null || sv restart \"${SVDIR:-$HOME/.config/service}/quickshell\" 2>/dev/null || true"]
    }
    // set-timezone talks to systemd-timedated over D-Bus; the shipped polkit
    // rule authorises it for the active user, so no password prompt.
    Process {
        id: tzApply
        stderr: StdioCollector { id: tzErr }
        onExited: code => {
            if (code === 0) { pg.applyDone(); return; }
            // pkexec: 126 is a prompt the person closed, 127 one they failed
            pg.tzError = code === 126 || code === 127 ? I18n.tr("That needs an administrator's password.")
                : tzErr.text.trim().split("\n").pop() || I18n.tr("That did not work.");
        }
    }
    Component.onCompleted: pg.readTz()

    SchemaPage {
        id: sp
        anchors.fill: parent
        anchors.leftMargin: Tokens.s6; anchors.rightMargin: Tokens.s6
        schema: pg.schema
        draft: pg.hub ? pg.hub.desktop.draft : null
        defaults: pg.hub ? pg.hub.desktop.defaults : ({})
        advanced: pg.hub ? pg.hub.advanced : true
        title: pg.pTitle
        eyebrow: pg.pEyebrow
        blurb: pg.hub && pg.hub.desktop.failure !== "" ? pg.hub.desktop.failure : pg.pBlurb
        query: pg.hub ? pg.hub.query : ""
        onEdited: (k, v) => { if (pg.hub) pg.hub.desktop.edit(k, v); }
        onPickRequested: (r) => { if (pg.hub) pg.hub.openPick(r); }
        onTimezonePickRequested: (r) => tzMap.open()

        BatteryCard {
            anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
            width: sp.cardWidth
            active: sp.tab === "Battery"
            visible: active && present && (pg.hub ? pg.hub.query : "") === ""
            twelveHour: pg.hub ? pg.hub.desktop.draft["time.format"] === "12-hour" : false
        }
        // loaded only where it shows, as it follows the sound devices
        Loader {
            anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
            width: sp.cardWidth
            active: sp.tab === "Alerts & sound" && (pg.hub ? pg.hub.query : "") === ""
            visible: active
            sourceComponent: MicCard {}
        }
    }

    TimezoneMap {
        id: tzMap
        anchors.fill: parent
        currentZone: pg.currentTimezone
        onApplied: (z) => pg.applyTimezone(z)
        onCanceled: tzMap.close()
    }
}
