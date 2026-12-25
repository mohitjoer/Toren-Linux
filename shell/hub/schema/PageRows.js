.pragma library
.import "DesktopShellPage.js" as Desktop
.import "GlobalPage.js" as Global

// What General and Appearance show: the desktop's own settings, split by their
// `page`, with the few rows kept elsewhere put in place. The pages and the
// Hub's search read the same lists, so search never finds a row a page hides.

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

var general = insertBefore(page("global"), globalRows(["timezone"]),
    function (r) { return r.tab !== "Basics"; });
var appearance = insertBefore(page("desktop-shell"), globalRows(["fontFamily", "fontSize"]),
    function (r) { return r.tab === "Clock & light"; });
