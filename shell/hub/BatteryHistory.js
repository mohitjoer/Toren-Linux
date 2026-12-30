.pragma library

// What the Battery card shows, worked out from UPower's own records. No QML
// types here, so it is testable. `gdbus` prints a device's properties as
// 'Name': <value> and its history as (time, value, state), newest first.

var CHARGING = 1, DISCHARGING = 2, FULL = 4, PENDING = 5;

// Slower than 1% in this many seconds is a sleeping computer, not a used one.
var ASLEEP = 1800;

function num(text, name) {
    var m = String(text).match(new RegExp("'" + name + "': <(?:[a-z]+\\d* )?(-?[\\d.]+(?:e[-+]?\\d+)?)>"));
    return m ? Number(m[1]) : 0;
}

// The limit the battery really has. UPower's own number is only what it would
// set if it were asked to.
function limitOf(text) {
    var m = String(text).match(/^limit=(\d+)$/m);
    return m ? Number(m[1]) : 0;
}

// The battery as it is now, or null when the text describes none.
function parseDevice(text) {
    if (!/'Percentage':/.test(String(text))) return null;
    return {
        pct: num(text, "Percentage"), state: num(text, "State"),
        energy: num(text, "Energy"), full: num(text, "EnergyFull"), design: num(text, "EnergyFullDesign"),
        rate: num(text, "EnergyRate"), toEmpty: num(text, "TimeToEmpty"),
        cycles: num(text, "ChargeCycles"), limit: limitOf(text)
    };
}

// Oldest first. UPower marks each of its starts with a 0 of unknown state; it
// stays in the list, as the end of what is known before it.
function parseHistory(text) {
    var re = /\((?:uint32 )?(\d+), ([\d.]+(?:e[-+]?\d+)?), (?:uint32 )?(\d+)\)/g;
    var out = [], m;
    while ((m = re.exec(String(text))) !== null)
        out.push({ t: Number(m[1]), v: Number(m[2]), s: Number(m[3]) });
    return out.reverse();
}

// Unbroken runs of readings, the last one brought up to now.
function runs(points, now, device) {
    var out = [], run = [];
    for (var i = 0; i < points.length; i++) {
        if (points[i].s === 0) {
            if (run.length) out.push(run);
            run = [];
        } else {
            run.push(points[i]);
        }
    }
    if (device) run.push({ t: now, v: device.pct, s: device.state });
    if (run.length) out.push(run);
    return out;
}

// Each stretch the battery drained over: { from, to, pct }.
function drains(all) {
    var out = [];
    for (var r = 0; r < all.length; r++) {
        for (var i = 1; i < all[r].length; i++) {
            var a = all[r][i - 1], b = all[r][i];
            if (b.s !== DISCHARGING || b.v > a.v) continue;
            // the charger was in until some moment before b: count it at b
            out.push({ from: a.s === DISCHARGING ? a.t : b.t, to: b.t, pct: a.v - b.v });
        }
    }
    return out;
}

// Percent an hour while in use on battery; 0 until ten minutes are on record.
function drainRate(list) {
    var pct = 0, secs = 0;
    for (var i = 0; i < list.length; i++) {
        var d = list[i], took = d.to - d.from;
        if (took <= 0 || took > ASLEEP * Math.max(1, d.pct)) continue;
        pct += d.pct;
        secs += took;
    }
    return secs >= 600 && pct > 0 ? pct / (secs / 3600) : 0;
}

// The ends of the bars: 24 clock hours, or 7 days, up to and including now.
function edges(now, week) {
    var d = new Date(now * 1000), out = [], i;
    if (week) {
        for (i = -6; i <= 1; i++)
            out.push(new Date(d.getFullYear(), d.getMonth(), d.getDate() + i).getTime() / 1000);
    } else {
        d.setMinutes(0, 0, 0);
        for (i = -23; i <= 1; i++) out.push(d.getTime() / 1000 + i * 3600);
    }
    return out;
}

// Percent used between each pair of edges.
function usage(list, at) {
    var out = [];
    for (var b = 0; b + 1 < at.length; b++) {
        var sum = 0;
        for (var i = 0; i < list.length; i++) {
            var d = list[i], took = d.to - d.from;
            if (took <= 0) {
                if (d.to >= at[b] && d.to < at[b + 1]) sum += d.pct;
                continue;
            }
            var share = Math.min(d.to, at[b + 1]) - Math.max(d.from, at[b]);
            if (share > 0) sum += d.pct * share / took;
        }
        out.push(sum);
    }
    return out;
}

// The top of the usage scale: a round number that halves cleanly.
function scaleTop(values) {
    var most = Math.max.apply(null, values.concat([0]));
    var tops = [10, 20, 50, 100, 200, 400, 800];
    for (var i = 0; i < tops.length; i++)
        if (most <= tops[i]) return tops[i];
    return Math.ceil(most / 1000) * 1000;
}

// The level at a moment, or null where nothing was recorded.
function levelAt(all, t) {
    for (var r = 0; r < all.length; r++) {
        var run = all[r];
        if (t < run[0].t || t > run[run.length - 1].t) continue;
        for (var i = 1; i < run.length; i++) {
            if (t > run[i].t) continue;
            var a = run[i - 1], b = run[i];
            var f = b.t > a.t ? (t - a.t) / (b.t - a.t) : 1;
            return { v: a.v + (b.v - a.v) * f, charging: b.s === CHARGING && b.v > a.v };
        }
    }
    return null;
}

// Hours left on battery: UPower's own figure while draining, else what the
// usual use would make of this charge. 0 when there is nothing to go by.
function hoursLeft(device, rate) {
    if (device.state === DISCHARGING && device.toEmpty > 0) return device.toEmpty / 3600;
    return rate > 0 ? device.pct / rate : 0;
}

// Hours until charging stops, at the charge limit if there is one.
function hoursToFull(device) {
    if (device.state !== CHARGING || device.rate <= 0 || device.full <= 0) return 0;
    var stop = device.limit > device.pct && device.limit <= 100 ? device.limit : 100;
    return Math.max(0, (stop - device.pct) / 100 * device.full / device.rate);
}

if (typeof module !== "undefined")
    module.exports = { parseDevice, parseHistory, runs, drains, drainRate, edges, usage, scaleTop, levelAt, hoursLeft, hoursToFull };
