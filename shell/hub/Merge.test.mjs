import fs from "node:fs";
import vm from "node:vm";
import assert from "node:assert/strict";
import test from "node:test";

const context = {};
vm.createContext(context);
vm.runInContext(fs.readFileSync(new URL("./Merge.js", import.meta.url), "utf8").replace(/^\.pragma library\s*/, ""), context);
const plain = v => JSON.parse(JSON.stringify(v));

test("each window keeps what the other one saved", () => {
    const base = { desktop: { appearance: { gapsIn: 5, rounding: 0 }, input: { sensitivity: 0 }, keybinds: [1] } };
    const mine = { desktop: { appearance: { gapsIn: 5, rounding: 0 }, input: { sensitivity: 0.5 }, keybinds: [1] } };
    const theirs = { desktop: { appearance: { gapsIn: 9, rounding: 0 }, input: { sensitivity: 0 }, keybinds: [1, 2] } };
    assert.deepEqual(plain(context.merge(base, mine, theirs)),
        { desktop: { appearance: { gapsIn: 9, rounding: 0 }, input: { sensitivity: 0.5 }, keybinds: [1, 2] } });
    assert.deepEqual(plain(context.merge(base, base, theirs)), theirs);
    assert.deepEqual(plain(context.merge(base, mine, base)), mine);
});

test("values added and removed on either side stay so", () => {
    assert.deepEqual(plain(context.merge({ a: 1, b: 1 }, { b: 1, c: 2 }, { a: 1, d: 3 })), { c: 2, d: 3 });
    assert.deepEqual(plain(context.merge({}, { apps: { files: "x" } }, {})), { apps: { files: "x" } });
    // both changed it: the one that is being edited now
    assert.deepEqual(plain(context.merge({ a: 1 }, { a: 2 }, { a: 3 })), { a: 2 });
});

test("a value can be left out", () => {
    const root = { a: { b: 1, c: 2 } };
    assert.deepEqual(plain(context.without(root, "a.b")), { a: { c: 2 } });
    assert.deepEqual(plain(context.without(root, "x.y")), root);
    assert.equal(root.a.b, 1);
});
