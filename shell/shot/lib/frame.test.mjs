import { test } from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
const require = createRequire(import.meta.url);
const { placeBar } = require("./frame.js");

const area = { x: 400, y: 300, w: 400, h: 400 };

test("the recording bar is never over the area", () => {
    assert.equal(placeBar(area, 200, 40, 1920, 1080, 10).y, 710);
    assert.equal(placeBar({ x: 0, y: 500, w: 800, h: 580 }, 200, 40, 1920, 1080, 10).y, 450);
    assert.equal(placeBar({ x: 0, y: 0, w: 800, h: 1080 }, 200, 40, 1920, 1080, 10).x, 810);
    assert.equal(placeBar({ x: 0, y: 0, w: 1920, h: 1080 }, 200, 40, 1920, 1080, 10), null);
});
