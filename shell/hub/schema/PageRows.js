.pragma library
.import "DesktopShellPage.js" as Desktop
.import "GlobalPage.js" as Global

// The desktop's own settings, split by the page each is on, with the few rows
// kept elsewhere put in place. The pages and the Hub's search read the same
// lists, so search never finds a row a page hides.

function globalRows(keys) {
    return Global.rows.filter(function (r) { return keys.indexOf(r.key) >= 0; });
}
// `add` goes in just before the first row `test` accepts.
function insertBefore(rows, add, test) {
    var at = 0;
    while (at < rows.length && !test(rows[at])) at++;
    return rows.slice(0, at).concat(add, rows.slice(at));
}
function page(name) {
    return Desktop.rows.filter(function (r) { return r.page === name; });
}

// pages that are these rows and nothing else
var general = globalRows(["timezone"]).concat(page("global"));
var appearance = insertBefore(page("desktop-shell"), globalRows(["fontFamily", "fontSize"]),
    function (r) { return r.tab === "Desktop clock"; });
var panels = page("panels");
var sound = page("sound");
var battery = page("battery");
// rows that Displays, Keyboard & mouse and Default apps show beside their own
var displays = page("displays");
var input = page("input");
var defaultApps = page("default-apps");

function group(rows, name) {
    return rows.filter(function (r) { return r.group === name; });
}
