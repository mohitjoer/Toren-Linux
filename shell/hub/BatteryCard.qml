pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import qs.Ui
import qs.Ui.Singletons
import "BatteryHistory.js" as History

// The battery at a glance, on General's Battery tab: how full it is, how long
// it lasts, how much it still holds of what it held new, and where the charge
// went. All of it is UPower's: its live readings and the week it keeps on
// record. A computer without a battery shows no card.
SettingCard {
    id: card

    // the bar clock's format, so the times here read like it
    property bool twelveHour: false
    property bool active: true

    property var device: null
    property var points: []
    property real now: Date.now() / 1000
    property string range: "24 hours"

    readonly property bool present: card.device !== null
    readonly property bool week: card.range === "7 days"
    readonly property var runs: History.runs(card.points, card.now, card.device)
    readonly property var drains: History.drains(card.runs)
    readonly property real drainRate: History.drainRate(card.drains)
    readonly property var edges: History.edges(card.now, card.week)
    readonly property var usage: History.usage(card.drains, card.edges)
    readonly property real usageTop: History.scaleTop(card.usage)

    title: I18n.tr("BATTERY")
    collapsible: false

    function duration(hours) {
        var mins = Math.round(hours * 60);
        // to five minutes: it is an estimate
        if (mins > 15) mins = Math.round(mins / 5) * 5;
        var h = Math.floor(mins / 60), m = mins % 60;
        if (h === 0) return I18n.tr("%1 min").arg(m);
        return m === 0 ? I18n.tr("%1 h").arg(h) : I18n.tr("%1 h %2 min").arg(h).arg(m);
    }
    function clock(t, short_) {
        var d = new Date(t * 1000);
        return Qt.formatDateTime(d, card.twelveHour ? (short_ ? "h ap" : "h:mm ap") : "hh:mm");
    }
    readonly property string headline: {
        if (!card.present) return "";
        var full = History.hoursToFull(card.device);
        if (full > 0) return I18n.tr("Charged in about %1").arg(card.duration(full));
        var left = History.hoursLeft(card.device, card.drainRate);
        if (left <= 0) return I18n.tr("Not enough use on battery yet to tell how long it lasts");
        return card.device.state === 2 ? I18n.tr("About %1 left").arg(card.duration(left))
            : I18n.tr("Would last about %1 unplugged").arg(card.duration(left));
    }
    readonly property string status: {
        if (!card.present) return "";
        var d = card.device;
        if (d.state === 1) return I18n.tr("Charging");
        if (d.state === 2 || d.state === 6) return I18n.tr("On battery");
        if (d.state === 4 || d.pct >= 99) return I18n.tr("Fully charged");
        if (d.state === 5 && d.limit > 0 && d.limit < 100) return I18n.tr("Plugged in, charging stops at %1%").arg(d.limit);
        return I18n.tr("Plugged in");
    }
    readonly property var facts: {
        if (!card.present) return [];
        var d = card.device, out = [];
        if (d.full > 0 && d.design > 0)
            out.push({ name: I18n.tr("Battery health"), value: Math.min(100, Math.round(d.full / d.design * 100)) + "%",
                note: I18n.tr("Holds %1 of the %2 Wh it held new").arg(Math.round(d.full)).arg(Math.round(d.design)) });
        if (card.drainRate > 0)
            out.push({ name: I18n.tr("Full charge lasts"), value: card.duration(100 / card.drainRate),
                note: I18n.tr("At your average use this week") });
        if (d.state === 1 || d.state === 2)
            out.push({ name: d.state === 1 ? I18n.tr("Charging at") : I18n.tr("Using now"), value: d.rate.toFixed(1) + " W", note: "" });
        else if (card.drainRate > 0 && d.full > 0)
            out.push({ name: I18n.tr("Average use"), value: (card.drainRate / 100 * d.full).toFixed(0) + " W", note: I18n.tr("While on battery") });
        if (d.cycles > 0)
            out.push({ name: I18n.tr("Charge cycles"), value: "" + d.cycles, note: "" });
        return out;
    }

    // ── UPower ──────────────────────────────────────────────────────────────
    // The first battery that powers the computer; a mouse's or a phone's does not.
    Process {
        id: read
        command: ["sh", "-c", "u=org.freedesktop.UPower; call() { gdbus call --system --timeout 5 -d $u \"$@\" 2>/dev/null; }\n"
            + "for d in $(call -o /org/freedesktop/UPower -m $u.EnumerateDevices | grep -o \"/org/[^']*/battery_[^']*\"); do\n"
            + "p=$(call -o $d -m org.freedesktop.DBus.Properties.GetAll $u.Device); case $p in *\"'PowerSupply': <true>\"*) ;; *) continue;; esac\n"
            + "echo \"$p\"; n=$(echo \"$p\" | sed -n \"s/.*'NativePath': <'\\([A-Za-z0-9_-]*\\)'>.*/\\1/p\"); echo \"limit=$(cat /sys/class/power_supply/$n/charge_control_end_threshold 2>/dev/null)\"\n"
            + "echo @; call -o $d -m $u.Device.GetHistory charge 604800 10000; exit; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                var parts = ("" + text).split("\n@\n");
                card.now = Date.now() / 1000;
                card.device = History.parseDevice(parts[0]);
                card.points = History.parseHistory(parts[1] || "");
            }
        }
    }
    Timer {
        interval: 15000; repeat: true; triggeredOnStart: true
        running: card.active
        onTriggered: read.running = true
    }

    // ── now ─────────────────────────────────────────────────────────────────
    Rectangle {
        width: parent.width
        height: nowCol.height + Tokens.s4 * 2
        radius: Tokens.radius
        color: Tokens.paperLift
        Column {
            id: nowCol
            x: Tokens.s4; y: Tokens.s4
            width: parent.width - Tokens.s4 * 2
            spacing: Tokens.s4

            Row {
                id: nowRow
                width: parent.width
                spacing: Tokens.s4
                Text {
                    id: pctText
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.present ? Math.round(card.device.pct) + "%" : ""
                    color: Tokens.ink
                    font.family: Tokens.display; font.pixelSize: Tokens.fHero; font.weight: Font.Bold
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: nowRow.width - pctText.width - nowRow.spacing
                    spacing: Tokens.s1
                    Text {
                        width: parent.width
                        text: card.headline
                        color: Tokens.ink; wrapMode: Text.WordWrap
                        font.family: Tokens.ui; font.pixelSize: Tokens.fRow; font.weight: Font.Medium
                    }
                    Text {
                        width: parent.width
                        text: card.status
                        color: Tokens.inkMuted; elide: Text.ElideRight
                        font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                    }
                }
            }

            // the charge, with a mark where charging stops
            Rectangle {
                id: gauge
                width: parent.width; height: Tokens.px(12)
                radius: Tokens.radius
                color: Tokens.tint16
                Rectangle {
                    readonly property bool low: card.present && card.device.state === 2 && card.device.pct <= 15
                    width: card.present ? parent.width * Math.min(100, card.device.pct) / 100 : 0
                    height: parent.height; radius: parent.radius
                    color: low ? Tokens.alert : Tokens.sun
                    Behavior on width { NumberAnimation { duration: Tokens.move; easing.type: Tokens.ease } }
                }
                Rectangle {
                    visible: card.present && card.device.limit > 0 && card.device.limit < 100
                    x: visible ? Math.round(parent.width * card.device.limit / 100) : 0
                    width: 2; height: parent.height + Tokens.s2
                    anchors.verticalCenter: parent.verticalCenter
                    color: Tokens.ink
                }
            }
            Grid {
                id: factGrid
                width: parent.width
                columns: Math.max(1, Math.min(card.facts.length, Math.floor(width / Tokens.px(170))))
                columnSpacing: Tokens.s4; rowSpacing: Tokens.s4
                Repeater {
                    model: card.facts
                    Column {
                        id: fact
                        required property var modelData
                        width: (factGrid.width - (factGrid.columns - 1) * factGrid.columnSpacing) / factGrid.columns
                        spacing: 2
                        Text {
                            width: parent.width; text: fact.modelData.name; elide: Text.ElideRight
                            color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                        }
                        Text {
                            width: parent.width; text: fact.modelData.value; elide: Text.ElideRight
                            color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.px(20); font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width; text: fact.modelData.note; visible: text !== ""; wrapMode: Text.WordWrap
                            color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fMicro
                        }
                    }
                }
            }
        }
    }

    // ── the record ──────────────────────────────────────────────────────────
    Rectangle {
        width: parent.width
        height: chartCol.height + Tokens.s4 * 2
        radius: Tokens.radius
        color: Tokens.paperLift
        Column {
            id: chartCol
            x: Tokens.s4; y: Tokens.s4
            width: parent.width - Tokens.s4 * 2
            spacing: Tokens.s3

            Seg {
                width: parent.width
                options: ["24 hours", "7 days"]
                current: card.range
                onChose: (k) => card.range = k
            }

            Item {
                id: plot
                width: parent.width
                height: usageBox.y + usageBox.height + Tokens.px(20)

                readonly property real gutter: Tokens.px(40)   // the scales, on the right
                readonly property real w: width - gutter
                readonly property real from: card.edges[0]
                readonly property real to: card.edges[card.edges.length - 1]
                readonly property int bars: card.usage.length
                function xOf(t) { return (t - plot.from) / (plot.to - plot.from) * plot.w; }

                readonly property bool pointed: over.hovered && over.point.position.x >= 0 && over.point.position.x <= plot.w
                readonly property real atX: over.point.position.x
                readonly property int atBar: {
                    var t = plot.from + plot.atX / plot.w * (plot.to - plot.from);
                    for (var i = 0; i < plot.bars; i++) if (t < card.edges[i + 1]) return i;
                    return plot.bars - 1;
                }
                HoverHandler { id: over }

                component Heading: Text {
                    color: Tokens.inkDim; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                    elide: Text.ElideRight
                }
                component Scale: Item {
                    id: scale
                    property var marks: []       // [text, 0..1 from the bottom]
                    Repeater {
                        model: scale.marks
                        Item {
                            id: mark
                            required property var modelData
                            y: Math.round(scale.height * (1 - modelData[1]))
                            Rectangle { width: plot.w; height: 1; color: Tokens.lineSoft }
                            Text {
                                x: plot.w + Tokens.s2; anchors.verticalCenter: parent.verticalCenter
                                text: mark.modelData[0]
                                color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fMicro
                            }
                        }
                    }
                }

                Heading {
                    id: levelHead
                    width: Math.min(implicitWidth, plot.width - key.width - Tokens.s3)
                    text: {
                        if (!plot.pointed) return I18n.tr("Battery level");
                        var t = plot.from + plot.atX / plot.w * (plot.to - plot.from);
                        var when = (card.week ? Qt.formatDateTime(new Date(t * 1000), "ddd ") : "") + card.clock(t, false);
                        if (t > card.now) return I18n.tr("Battery level");
                        var l = History.levelAt(card.runs, t);
                        return when + "  " + (l === null ? I18n.tr("no record")
                            : Math.round(l.v) + "%" + (l.charging ? ", " + I18n.tr("Charging").toLowerCase() : ""));
                    }
                }
                Row {
                    id: key
                    anchors { right: parent.right; verticalCenter: levelHead.verticalCenter }
                    spacing: Tokens.s2
                    Rectangle { width: Tokens.px(10); height: width; color: Tokens.tint16; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: I18n.tr("Charging"); color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fMicro }
                }

                Scale {
                    id: levelBox
                    y: levelHead.height + Tokens.s3
                    width: parent.width; height: Tokens.px(120)
                    marks: [["100%", 1], ["50%", 0.5], ["0%", 0]]
                    Canvas {
                        id: line
                        width: plot.w; height: parent.height
                        readonly property var redrawOn: [card.runs, card.edges, Tokens.sun, Tokens.tint16, width, height]
                        onRedrawOnChanged: requestPaint()
                        onPaint: {
                            var c = getContext("2d");
                            c.reset();
                            c.beginPath(); c.rect(0, 0, width, height); c.clip();
                            var y = function (v) { return 1 + (height - 2) * (1 - v / 100); };
                            for (var r = 0; r < card.runs.length; r++) {
                                var run = card.runs[r], i;
                                // one block a charge: strips would show their seams
                                c.fillStyle = Tokens.tint16;
                                for (i = 0; i < run.length; i++) {
                                    if (run[i].s !== 1) continue;
                                    var first = i;
                                    while (i + 1 < run.length && run[i + 1].s === 1) i++;
                                    c.fillRect(plot.xOf(run[first].t), 0, plot.xOf(run[i].t) - plot.xOf(run[first].t), height);
                                }
                                c.beginPath();
                                for (i = 0; i < run.length; i++)
                                    c.lineTo(plot.xOf(run[i].t), y(run[i].v));
                                c.strokeStyle = Tokens.sun; c.lineWidth = 2; c.lineJoin = "round"; c.lineCap = "round";
                                c.stroke();
                            }
                        }
                    }
                }

                Heading {
                    id: usageHead
                    y: levelBox.y + levelBox.height + Tokens.s5
                    width: plot.width
                    text: {
                        if (!plot.pointed || card.edges[plot.atBar] > card.now)
                            return card.week ? I18n.tr("Battery used each day") : I18n.tr("Battery used each hour");
                        var a = card.edges[plot.atBar], b = card.edges[plot.atBar + 1];
                        return (card.week ? Qt.formatDateTime(new Date(a * 1000), "dddd") : card.clock(a, true) + " – " + card.clock(b, true))
                            + "  " + I18n.tr("%1% used").arg(Math.round(card.usage[plot.atBar]));
                    }
                }
                Scale {
                    id: usageBox
                    y: usageHead.y + usageHead.height + Tokens.s3
                    width: parent.width; height: Tokens.px(90)
                    marks: [[card.usageTop + "%", 1], [card.usageTop / 2 + "%", 0.5], ["0%", 0]]
                    Repeater {
                        model: plot.bars
                        Rectangle {
                            required property int index
                            readonly property real x0: plot.xOf(card.edges[index])
                            readonly property real slot: plot.xOf(card.edges[index + 1]) - x0
                            readonly property real used: card.usage[index] ?? 0
                            width: Math.min(Tokens.px(28), slot - 2)
                            x: x0 + (slot - width) / 2
                            height: used > 0 ? Math.max(2, usageBox.height * used / card.usageTop) : 0
                            y: usageBox.height - height
                            topLeftRadius: Math.min(4, height, Tokens.radius); topRightRadius: topLeftRadius
                            color: Tokens.sun
                            opacity: plot.pointed && plot.atBar !== index ? 0.55 : 1
                        }
                    }
                }
                // the hours or the days, under both
                Repeater {
                    model: card.edges.length - 1
                    Text {
                        required property int index
                        visible: card.week || index % (plot.w < Tokens.px(420) ? 6 : 4) === 0
                        x: card.week ? plot.xOf((card.edges[index] + card.edges[index + 1]) / 2) - width / 2 : plot.xOf(card.edges[index])
                        y: usageBox.y + usageBox.height + Tokens.s1
                        text: card.week ? Qt.formatDateTime(new Date(card.edges[index] * 1000), "ddd") : card.clock(card.edges[index], true)
                        color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fMicro
                    }
                }
                Rectangle {
                    visible: plot.pointed
                    x: Math.round(plot.atX); y: levelBox.y
                    width: 1; height: levelBox.height
                    color: Tokens.lineStrong
                }
            }
            Text {
                width: parent.width
                text: I18n.tr("Breaks in the line are times with no record, such as while the computer was off.")
                color: Tokens.inkFaint; wrapMode: Text.WordWrap
                font.family: Tokens.ui; font.pixelSize: Tokens.fMicro
            }
        }
    }
}
