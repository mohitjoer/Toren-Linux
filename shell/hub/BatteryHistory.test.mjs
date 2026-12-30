import fs from "node:fs";
import vm from "node:vm";
import assert from "node:assert/strict";
import test from "node:test";

const ctx = {};
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(new URL("./BatteryHistory.js", import.meta.url), "utf8").replace(/^\.pragma library\s*/, ""), ctx);
const plain = v => JSON.parse(JSON.stringify(v));

const props = "({'NativePath': <'BAT1'>, 'Energy': <52.7>, 'EnergyFull': <66.29>, 'EnergyFullDesign': <90.0>, 'EnergyRate': <0.0>, 'ChargeCycles': <-1>, 'TimeToEmpty': <int64 0>, 'Percentage': <80.0>, 'State': <uint32 5>, 'ChargeEndThreshold': <uint32 80>},)\nlimit=60";

test("a device's properties are read from gdbus", () => {
    const d = ctx.parseDevice(props);
    assert.deepEqual([d.pct, d.state, d.energy, d.full, d.design, d.cycles, d.limit], [80, 5, 52.7, 66.29, 90, -1, 60]);
    assert.equal(ctx.parseDevice(props.replace("=60", "=")).limit, 0, "UPower's number is not the battery's");
    assert.equal(ctx.parseDevice(""), null);
    assert.equal(ctx.parseDevice("Error: no such device"), null);
});

test("history comes oldest first and a restart parts it", () => {
    const h = ctx.parseHistory("([(uint32 400, 50.0, uint32 2), (400, 0.0, 0), (300, 60.0, 2), (200, 6.1e1, 2)],)");
    assert.deepEqual(plain(h).map(p => [p.t, p.v, p.s]), [[200, 61, 2], [300, 60, 2], [400, 0, 0], [400, 50, 2]]);
    const r = plain(ctx.runs(h, 500, { pct: 49, state: 2 }));
    assert.deepEqual(r.map(x => x.map(p => p.v)), [[61, 60], [50, 49]]);
    assert.deepEqual(plain(ctx.drains(r)).map(d => d.pct), [1, 1], "the drop across the restart is not counted");
});

test("only use on battery counts, and sleep does not slow the average", () => {
    const run = [
        { t: 0, v: 80, s: 5 }, { t: 7200, v: 79, s: 2 },   // unplugged just before 7200
        { t: 7800, v: 69, s: 2 },                          // 10% in ten minutes
        { t: 36600, v: 68, s: 2 },                         // asleep for eight hours
        { t: 37200, v: 75, s: 1 }                          // charging
    ];
    const d = plain(ctx.drains([run]));
    assert.deepEqual(d, [{ from: 7200, to: 7200, pct: 1 }, { from: 7200, to: 7800, pct: 10 }, { from: 7800, to: 36600, pct: 1 }]);
    assert.equal(Math.round(ctx.drainRate(d)), 60);
    assert.equal(ctx.drainRate(d.slice(0, 1)), 0, "too little to go by");
});

test("use is shared between the hours it spans and none is lost", () => {
    const now = new Date(2026, 11, 25, 14, 30).getTime() / 1000;
    const at = plain(ctx.edges(now, false));
    assert.equal(at.length, 25);
    assert.ok(at[23] <= now && now < at[24]);
    const u = plain(ctx.usage([{ from: at[20] + 1800, to: at[21] + 1800, pct: 40 }, { from: at[22], to: at[22], pct: 1 }], at));
    assert.deepEqual([u[20], u[21], u[22]], [20, 20, 1]);
    const week = plain(ctx.edges(now, true));
    assert.equal(week.length, 8);
    assert.equal(new Date(week[6] * 1000).getDate(), 25);
});

test("time left and time to full", () => {
    assert.equal(ctx.hoursLeft({ state: 2, toEmpty: 5400, pct: 50 }, 10), 1.5);
    assert.equal(ctx.hoursLeft({ state: 5, toEmpty: 0, pct: 80 }, 40), 2);
    assert.equal(ctx.hoursLeft({ state: 5, toEmpty: 0, pct: 80 }, 0), 0);
    assert.equal(ctx.hoursToFull({ state: 1, rate: 50, full: 100, pct: 30, limit: 80 }), 1);
    assert.equal(ctx.hoursToFull({ state: 1, rate: 70, full: 100, pct: 30, limit: 0 }), 1);
    assert.equal(ctx.hoursToFull({ state: 5, rate: 0, full: 100, pct: 80, limit: 80 }), 0);
});

test("the level under the pointer", () => {
    const r = [[{ t: 0, v: 50, s: 2 }, { t: 100, v: 40, s: 2 }], [{ t: 200, v: 40, s: 1 }, { t: 300, v: 60, s: 1 }]];
    assert.deepEqual(plain(ctx.levelAt(r, 50)), { v: 45, charging: false });
    assert.equal(ctx.levelAt(r, 150), null);
    assert.deepEqual(plain(ctx.levelAt(r, 250)), { v: 50, charging: true });
    assert.equal(ctx.scaleTop([3, 61]), 100);
    assert.equal(ctx.scaleTop([]), 10);
});
