import fs from "node:fs";
import vm from "node:vm";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import test from "node:test";

// The Hub catalogue is three lists that must agree: the rail groups, the
// pageFile map and the search index's sectionRows. They are all hand-written
// in Hub.qml, so they drift — a page with no file rendered the porting plate,
// a schema page missing from sectionRows was invisible to search, and two
// sections answering to "Desktop" made search results and saved sections
// ambiguous. These tests pin the agreement instead of rediscovering it.

const hubDir = new URL("./", import.meta.url);
const hub = fs.readFileSync(new URL("Hub.qml", hubDir), "utf8");

// the rail catalogue: keys and names, in order
const groupsBlock = hub.match(/readonly property var groups: \[([\s\S]*?)\n    \]\n/)[1];
const read = block => [...block.matchAll(/\{\s*key:\s*"([^"]+)",\s*name:\s*"([^"]+)"/g)]
    .map(m => ({ key: m[1], name: m[2] }));
const items = read(groupsBlock);

test("rail names are unique and keys are unique", () => {
    assert.ok(items.length >= 15, `expected the full catalogue, parsed ${items.length}`);
    const dup = (list) => list.filter((v, i) => list.indexOf(v) !== i);
    assert.deepEqual(dup(items.map(i => i.name)), [], "duplicate rail names");
    assert.deepEqual(dup(items.map(i => i.key)), [], "duplicate rail keys");
});

test("every rail section has a page file that exists", () => {
    const pageFileBody = hub.match(/function pageFile\(s\) \{([\s\S]*?)\n    \}/)[1];
    for (const { key } of items) {
        const m = pageFileBody.match(new RegExp(`"${key}":\\s*"([A-Za-z]+)"`))
            || pageFileBody.match(new RegExp(`map\\.${key}\\s*=\\s*"([A-Za-z]+)"`));
        assert.ok(m, `${key} has no pageFile entry`);
        const file = new URL(`pages/${m[1]}.qml`, hubDir);
        assert.ok(fs.existsSync(file), `${key} -> ${file.pathname} does not exist`);
    }
});

test("the search index covers the schema-backed pages, Global included", () => {
    const sectionRows = hub.match(/readonly property var sectionRows: \(\{([\s\S]*?)\n    \}\)/)[1];
    for (const key of ["global", "desktop-shell", "panels", "sound", "battery", "default-apps", "windowmanager", "keybinds", "input", "gpu", "displays"]) {
        assert.ok(sectionRows.includes(`"${key}":`), `sectionRows has no ${key} rows for search`);
    }
    for (const rows of ["general", "appearance", "panels", "sound", "battery", "defaultApps", "input", "displays"])
        assert.ok(sectionRows.includes(`PageRows.${rows}`), `search does not read PageRows.${rows}`);
});

test("no dead catalogue machinery remains in Hub.qml", () => {
    // jpName was an all-empty map rendered as a blank seal in every search
    // result; pageMeta was always the empty fallback; isWired/wired marked a
    // ported/unported split that no longer exists (every section has a page).
    for (const dead of ["jpName", "pageMeta", "isWired", "wired: true", "wired === true"]) {
        assert.ok(!hub.includes(dead), `Hub.qml still carries dead "${dead}"`);
    }
});

test("the sheet's steppers and sliders share one range accessor", () => {
    const sheet = fs.readFileSync(new URL("SettingsSheet.qml", hubDir), "utf8");
    assert.ok(sheet.includes("function rowLo"), "rowLo helper missing");
    assert.ok(sheet.includes("function rowHi"), "rowHi helper missing");
    assert.match(sheet, /from:\s*sheet\.rowLo\(srow\.r\)/, "a stepper still reads lo directly");
    assert.match(sheet, /to:\s*sheet\.rowHi\(srow\.r/, "a stepper still reads hi directly");
});

function loadRows(name) {
    const source = fs.readFileSync(new URL(`schema/${name}`, hubDir), "utf8").replace(/^\.pragma library\s*/, "");
    const context = {};
    vm.createContext(context);
    vm.runInContext(source, context);
    return context.rows;
}

test("desktop-shell rows cover the audited Config.qml settings, all ranged", () => {
    const rows = loadRows("DesktopShellPage.js");
    const keys = new Set(rows.map(r => r.key));
    for (const key of [
        "bar.resources.cpuWarningThreshold",
        "appearance.transparency.contentTransparency",
        "apps.terminal",
        "tray.showItemId", "sidebar.quickSliders.showMic", "osk.layout",
    ]) {
        assert.ok(keys.has(key), `DesktopShellPage has no row for ${key}`);
    }
    for (const r of rows) {
        if (r.ctl === "step" || r.ctl === "slid") {
            const ranged = (r.lo !== undefined && r.hi !== undefined)
                || (r.from !== undefined && r.to !== undefined);
            assert.ok(ranged, `${r.key} (${r.ctl}) carries no range`);
        }
        assert.ok(r.label, `row ${r.key} has no label`);
    }
});

// PageRows.js as the pages load it, its two imports resolved by hand.
function loadPageRows() {
    const source = fs.readFileSync(new URL("schema/PageRows.js", hubDir), "utf8").replace(/^\.(pragma|import) .*$/gm, "");
    const context = { Desktop: { rows: loadRows("DesktopShellPage.js") }, Global: { rows: loadRows("GlobalPage.js") } };
    vm.createContext(context);
    vm.runInContext(source, context);
    return context;
}

const PAGES = ["general", "appearance", "panels", "sound", "battery", "displays", "input", "defaultApps"];

test("every desktop setting is on exactly one page, and on the one its name says", () => {
    const pages = loadPageRows();
    const shown = PAGES.flatMap(p => pages[p].map(r => r.key));
    assert.equal(new Set(shown).size, shown.length, "a setting is on two pages, or twice on one");
    const wanted = [...loadRows("DesktopShellPage.js").map(r => r.key), "timezone", "fontFamily", "fontSize"];
    assert.deepEqual([...shown].sort(), wanted.sort());
    const places = {
        general: ["timezone", "time.format", "search.engineBaseUrl", "screenSnip.savePath", "regionSelector.rect.showAimLines"],
        appearance: ["toren.wallpaperPicker", "appearance.palette.type", "fontFamily", "toren.gtkRoundedCorners", "widgets.clockEnabled"],
        panels: ["toren.barPosition", "toren.barDesign", "bar.thickness", "bar.frame", "bar.sections.clock", "dock.enable",
            "bar.resources.cpuWarningThreshold", "sidebar.quickToggles.style"],
        sound: ["audio.protection.enable", "sounds.theme", "notifications.timeout", "notifications.forceMonitor.enable", "osd.timeout"],
        battery: ["battery.low", "battery.automaticSuspend", "toren.chargeLimit"],
        displays: ["light.night.automatic", "light.antiFlashbang.enable"],
        input: ["interactions.scrolling.mouseScrollFactor", "osk.layout"],
        defaultApps: ["apps.terminal"],
    };
    for (const [page, keys] of Object.entries(places))
        for (const key of keys)
            assert.ok(pages[page].some(r => r.key === key), `${key} is not on ${page}`);
    assert.equal(pages.appearance[0].key, "toren.wallpaperPicker", "the wallpaper is not first on Appearance");
});

test("the hand-built pages show every desktop setting that search sends there", () => {
    const { displays, input, group } = loadPageRows();
    const src = name => fs.readFileSync(new URL(`pages/${name}.qml`, hubDir), "utf8");
    for (const r of displays)
        assert.ok(src("DisplaysPage").includes(`"${r.key}"`), `Displays does not show ${r.key}`);
    for (const name of new Set(input.map(r => r.group))) {
        assert.ok(src("InputPage").includes(`PageRows.group(PageRows.input, "${name}")`), `Keyboard & mouse does not show ${name}`);
        assert.ok(group(input, name).length > 0);
    }
    assert.ok(src("DefaultAppsPage").includes("PageRows.defaultApps"));
});

test("a card is never only rarely needed settings, and a setting another waits for is not hidden", () => {
    const pages = loadPageRows();
    for (const p of PAGES) {
        const rows = pages[p], hidden = new Set(rows.filter(r => r.adv).map(r => r.key));
        for (const r of rows) {
            assert.ok(rows.some(o => o.tab === r.tab && o.group === r.group && !o.adv), `${p}: ${r.group} shows nothing at first`);
            if (!r.adv)
                for (const k of Object.keys(r.when || {})) assert.ok(!hidden.has(k), `${r.key} waits for the folded ${k}`);
        }
    }
});

test("the look, the bar, the windows and the shortcuts are pages of Settings, right after General", () => {
    assert.deepEqual(items.slice(0, 7).map(i => i.key),
        ["global", "desktop-shell", "panels", "windowmanager", "windowrules", "appoverrides", "keybinds"]);
    const canonical = new Function("s", hub.match(/function canonicalSection\(s\) \{([\s\S]*?)\n    \}/)[1]);
    for (const old of ["appearance", "tweaks", "desktop"])
        assert.equal(canonical(old), "desktop-shell", `hub open ${old} does not open Appearance`);
    assert.equal(canonical("bar"), "panels");
    assert.equal(canonical("windows"), "windowmanager");
    const launcher = fs.readFileSync(new URL("../../session/applications/toren-hub.desktop", hubDir), "utf8");
    for (const word of ["tweaks", "theme", "shortcuts"])
        assert.match(launcher, new RegExp(`^Keywords=.*;${word};`, "m"), `the launcher does not find Settings by "${word}"`);
});

test("every tab and every card has its rows in one run, and every section an icon", () => {
    const pages = loadPageRows();
    for (const p of PAGES)
        for (const of of [r => r.tab, r => `${r.tab}/${r.group}`]) {
            const runs = pages[p].map(of).filter((t, i, a) => t !== a[i - 1]);
            assert.equal(new Set(runs).size, runs.length, `${p}: split: ${runs}`);
        }
    const icons = hub.match(/readonly property var groupIcon: \(\{([\s\S]*?)\}\)/)[1];
    for (const [, name] of hub.matchAll(/\{ name: "([^"]+)", items:/g))
        assert.ok(icons.includes(`"${name}":`), `${name} has no icon`);
});

test("the settings window follows the Rounded corners setting, and rounded is the default", () => {
    const tokens = fs.readFileSync(new URL("../Ui/Singletons/Tokens.qml", hubDir), "utf8");
    assert.ok(tokens.includes("radiusOverride"), "Tokens has no radius override for a sharp surface");
    assert.ok(tokens.includes("radiusCardOverride"), "Tokens has no radiusCard override for a sharp surface");
    const entry = fs.readFileSync(new URL("HubWindow.qml", hubDir), "utf8");
    assert.match(entry, /property: "radiusOverride"; value: win\.corners/, "the window's radii do not follow the setting");
    assert.match(entry, /property: "radiusCardOverride"; value: win\.corners/, "the card radii do not follow the setting");
    assert.match(entry, /corners: hubItem\.desktop\.gtkRounded \? -1 : 0/);
    assert.equal(loadRows("DesktopShellPage.js").find(r => r.key === "toren.gtkRoundedCorners").def, true);
    const session = fs.readFileSync(new URL("../../session/toren-session", hubDir), "utf8");
    assert.doesNotMatch(session, /sharp-gtk/, "a first login makes the corners square");
    // No hard-wired pills: they would stay round with square corners.
    const pill = /radius: Tokens\.cards \? (height \/ 2|Tokens\.px\(8\))/g;
    for (const [name, allowed] of [["Sw.qml", 0], ["Btn.qml", 0], ["Seg.qml", 0], ["Tabs.qml", 0]]) {
        const src = fs.readFileSync(new URL(`../Ui/${name}`, hubDir), "utf8");
        assert.equal((src.match(pill) || []).length, allowed,
            `${name} has an unexpected number of pill corners in the card look`);
    }
});

test("DesktopShellPage.js is what its generator writes", (t) => {
    const gen = spawnSync("python3", [new URL("schema/desktop-shell-rows.py", hubDir).pathname], { encoding: "utf8" });
    if (gen.error) {
        t.skip(`python3 unavailable: ${gen.error.message}`);
        return;
    }
    assert.equal(gen.status, 0, `generator failed: ${gen.stderr}`);
    const committed = fs.readFileSync(new URL("schema/DesktopShellPage.js", hubDir), "utf8");
    assert.equal(gen.stdout, committed,
        "DesktopShellPage.js has drifted from desktop-shell-rows.py; regenerate it");
});

test("the settings window has an X that closes it and no minimise button", () => {
    const entry = fs.readFileSync(new URL("HubWindow.qml", hubDir), "utf8");
    assert.match(entry, /id:\s*exitBtn[\s\S]*anchors\s*\{[^}]*right:\s*parent\.right[^}]*top:\s*parent\.top[\s\S]*text:\s*"close"[\s\S]*onTapped:\s*hubItem\.requestQuit\(\)/,
        "hub.qml has no top-right X button routed through hubItem.requestQuit()");
    assert.match(entry, /Accessible\.name:\s*I18n\.tr\("Exit"\)/,
        "the close button has no Exit accessible name");
    assert.doesNotMatch(entry, /titlebar/, "the settings window has no title bar");
    assert.doesNotMatch(entry, /minBtn|win\.minimized/,
        "the settings window should not have a minimise button");
});

test("settings sheet keeps card/row models stable across draft edits and hub window resizable", () => {
    const sheet = fs.readFileSync(new URL("SettingsSheet.qml", hubDir), "utf8");
    assert.ok(sheet.includes("readonly property var structRows:"),
        "SettingsSheet must separate structural rows from draft-gated visibility");
    assert.match(sheet, /model:\s*card\.allGroupRows/,
        "SettingRow Repeater must bind to structural group rows, not draft-filtered rows");
    const entry = fs.readFileSync(new URL("HubWindow.qml", hubDir), "utf8");
    assert.ok(!entry.includes("maximumSize:"),
        "hub.qml must not lock maximumSize and block compositor/user resizing");
});
