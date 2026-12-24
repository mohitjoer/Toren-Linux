// Places the recording bar.

/**
 * Where a w by h bar fits beside the area without covering it: below, above, right,
 * left. null when the area fills the screen, as the bar would be in the recording.
 */
function placeBar(sel, w, h, sw, sh, gap) {
    var x = Math.max(8, Math.min(sel.x + sel.w / 2 - w / 2, sw - w - 8));
    var y = Math.max(8, Math.min(sel.y + sel.h / 2 - h / 2, sh - h - 8));
    if (sel.y + sel.h + gap + h <= sh) return { x: x, y: sel.y + sel.h + gap };
    if (sel.y - gap - h >= 0) return { x: x, y: sel.y - gap - h };
    if (sel.x + sel.w + gap + w <= sw) return { x: sel.x + sel.w + gap, y: y };
    if (sel.x - gap - w >= 0) return { x: sel.x - gap - w, y: y };
    return null;
}

if (typeof module !== "undefined" && module.exports) {
    module.exports = { placeBar: placeBar };
}
