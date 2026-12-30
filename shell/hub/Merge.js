.pragma library
// Two windows, Settings and Tweaks, edit parts of one file.

function isMap(v) { return v !== null && typeof v === "object" && !Array.isArray(v); }
function same(a, b) { return JSON.stringify(a) === JSON.stringify(b); }
function copy(v) { return v === undefined ? undefined : JSON.parse(JSON.stringify(v)); }

// `theirs`, with what changed between `base` and `mine`. Lists count as one value.
function merge(base, mine, theirs) {
    if (!isMap(mine) || !isMap(theirs))
        return copy(same(base, mine) ? theirs : mine);
    var out = {}, b = isMap(base) ? base : {};
    Object.keys(Object.assign({}, theirs, mine)).forEach(function (k) {
        var v = merge(b[k], mine[k], theirs[k]);
        if (v !== undefined)
            out[k] = v;
    });
    return out;
}

// A copy of `root` that lacks the value at `path` ("a.b.c").
function without(root, path) {
    var d = copy(root), parts = path.split("."), cur = d;
    for (var i = 0; i < parts.length - 1; i++) {
        cur = cur[parts[i]];
        if (!isMap(cur))
            return root;
    }
    delete cur[parts[parts.length - 1]];
    return d;
}
