function statusLabels(item) {
    var labels = [];
    if (isUnavailable(item))
        labels.push(unavailableLabel(item));
    if (isDownloadPaused(item))
        labels.push("UNDER CONSTRUCTION");
    if (item && item.updateAvailable)
        labels.push("UPDATE");
    if (item && item.active)
        labels.push("ACTIVE");
    else if (item && item.enabled)
        labels.push("ENABLED");
    else if (item && Number(item.installedCount || 0) > 0 && Number(item.totalCount || 0) > 0)
        labels.push(String(item.installedCount) + " / " + String(item.totalCount) + " INSTALLED");
    else if (item && item.installed && !isTheme(item))
        labels.push("INSTALLED");
    else if (!isDownloadPaused(item) && !isUnavailable(item))
        labels.push("AVAILABLE");
    return labels;
}

// Themes and the styles of the bar and the dock are all on the computer already;
// one of each is on.
function isTheme(item) {
    return Boolean(item && ["themes", "barstyles", "dockstyles"].indexOf(item.category) >= 0);
}

// Themes and widgets are chosen by how they look, so their card is mostly picture.
function hasPicture(item) {
    return Boolean((isTheme(item) || item && item.category === "plugins")
            && (item.artRaw || item.art));
}

function isInstalled(item) {
    return Boolean(item && (item.installed || item.active || item.enabled || Number(item.installedCount || 0) > 0));
}

// downloadPaused: an item the catalogue has frozen. It stays listed and an
// installed copy can still be removed, but every install/update surface must
// treat it as unavailable and surface the reason instead of a download.
function isDownloadPaused(item) {
    return Boolean(item && item.downloadPaused);
}

function downloadPauseReason(item) {
    return isDownloadPaused(item) ? String((item && item.downloadPauseReason) || "") : "";
}

// unavailable: a product this machine cannot run, because the catalogue wrote it
// for another window manager or another edition (package manager). It is
// refused for install and update by the backend (a client cannot bypass that),
// stays listed, and keeps any installed copy removable; every surface here must
// show it greyed with the reason instead of an action that cannot work.
function isUnavailable(item) {
    return Boolean(item && item.unavailable);
}

// The chip and the disabled action name the cause: the window manager the
// product wants, taken from the product itself rather than from a list of names
// here, or this system when the edition is what rules it out.
function unavailableLabel(item) {
    if (!isUnavailable(item))
        return "";
    if (item.unavailableEdition)
        return "NOT ON THIS SYSTEM";
    var want = String((item && item.requiredWindowManager) || "").toUpperCase();
    return want.length > 0 ? want + " ONLY" : "UNAVAILABLE";
}

function unavailableReason(item) {
    return isUnavailable(item) ? String((item && item.unavailableReason) || "") : "";
}

// pluginKind classifies a plugin by its host surface. Sidebar-only plugins stay
// in the all-plugins view instead of falling through to the desktop tab.
function pluginKind(item) {
    var hosts = (item && item.metadata && Array.isArray(item.metadata.hosts)) ? item.metadata.hosts : [];
    if (hosts.indexOf("topbarGlyph") !== -1)
        return "bar";
    if (hosts.indexOf("desktopWidget") !== -1 || hosts.indexOf("framePopout") !== -1)
        return "desktop";
    return hosts.indexOf("sidebarCard") !== -1 ? "sidebar" : "desktop";
}

function searchText(item) {
    if (!item)
        return "";
    if (item.searchIndex)
        return String(item.searchIndex);
    return [
        item.id,
        item.category,
        item.categoryName,
        item.name,
        item.summary,
        item.description,
        item.author,
        item.version,
        item.kind,
        item.license,
        item.verificationStatus,
        item.metadata && item.metadata.marketplaceCategory,
        item.metadata && item.metadata.topic,
        (item.tags || []).join(" "),
        statusLabels(item).join(" ")
    ].filter(Boolean).join(" ").toLowerCase();
}

function matchesQuery(item, query) {
    var terms = String(query || "").trim().toLowerCase().split(/\s+/).filter(Boolean);
    if (terms.length === 0)
        return true;
    // A live search result was matched by its source (typos, keywords and
    // translations included), so the literal text test would wrongly drop it.
    if (item && item.remoteMatch === true)
        return true;
    var haystack = searchText(item);
    return terms.every(function(term) { return haystack.indexOf(term) !== -1; });
}

function filter(items, options) {
    var source = Array.isArray(items) ? items : [];
    var opts = options || {};
    return source.filter(function(item) {
        if (opts.category && item.category !== opts.category)
            return false;
        if (opts.installedOnly && !isInstalled(item))
            return false;
        if (opts.updatesOnly && !item.updateAvailable)
            return false;
        if (opts.provider && (item.metadata && item.metadata.provider ? item.metadata.provider : "Community") !== opts.provider)
            return false;
        if (opts.topic && !(item.metadata && item.metadata.topic === opts.topic))
            return false;
        if (opts.tag && (item.tags || []).indexOf(opts.tag) === -1)
            return false;
        if (opts.pluginKind && pluginKind(item) !== opts.pluginKind)
            return false;
        return matchesQuery(item, opts.query);
    });
}

function groupSearch(items, query) {
    return filter(items, { query: query });
}

// mulberry32: a tiny deterministic PRNG, so a given seed always yields the same
// sequence. Discover seeds it with the day number: the page rotates daily but
// holds still while you browse.
function mulberry32(a) {
    return function() {
        a |= 0; a = (a + 0x6D2B79F5) | 0;
        var t = Math.imul(a ^ (a >>> 15), 1 | a);
        t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
}

// shuffleSeeded: Fisher-Yates with a seeded PRNG. Returns a new array (never
// mutates the input), so the same seed always produces the same order.
function shuffleSeeded(items, seed) {
    var a = (Array.isArray(items) ? items : []).slice();
    var rand = mulberry32(Number(seed) || 1);
    for (var i = a.length - 1; i > 0; i--) {
        var j = Math.floor(rand() * (i + 1));
        var tmp = a[i]; a[i] = a[j]; a[j] = tmp;
    }
    return a;
}

// The topics the backend sorts apps into, in the order the window lists them.
function appTopics() {
    return [
        { key: "browsers", label: "Browsers", symbol: "language" },
        { key: "social", label: "Chat and mail", symbol: "chat" },
        { key: "games", label: "Games", symbol: "sports_esports" },
        { key: "media", label: "Music and video", symbol: "play_circle" },
        { key: "design", label: "Photos and design", symbol: "brush" },
        { key: "work", label: "Office and learning", symbol: "description" },
        { key: "development", label: "Developer tools", symbol: "terminal" },
        { key: "tools", label: "Tools", symbol: "build" }
    ];
}

function topicSymbol(item) {
    var key = item && item.metadata && item.metadata.topic;
    var topic = appTopics().filter(function(entry) { return entry.key === key; })[0];
    return topic ? topic.symbol : "";
}

// Its place on Flathub's list of most installed apps; far behind when not on it.
function popularity(item) {
    return Number(item && item.metadata && item.metadata.rank) || 9999;
}

function sortPopular(items) {
    return (Array.isArray(items) ? items : []).slice().sort(function(a, b) {
        return popularity(a) - popularity(b)
                || displayName(a).toLowerCase().localeCompare(displayName(b).toLowerCase())
                || itemKey(a).localeCompare(itemKey(b));
    });
}

// eligiblePool: the Discover hero candidates, best tier first (real art and
// something new to install, then anything new, then any real art, then the rest).
function eligiblePool(source) {
    var ok = source.filter(function(x) { return !x.sourceError; });
    var withArt = ok.filter(function(x) { return x.art; });
    var offered = function(x) { return !isInstalled(x) && !isUnavailable(x) && !isDownloadPaused(x); };
    var fresh = withArt.filter(offered);
    if (fresh.length) return fresh;
    fresh = ok.filter(offered);
    if (fresh.length) return fresh;
    return withArt.length ? withArt : ok;
}

// featured: the Discover hero. With no seed it is deterministic (first eligible),
// preserving the legacy order; with a day seed it rotates through the pool.
function featured(items, seed) {
    var pool = eligiblePool(Array.isArray(items) ? items : []);
    if (!pool.length)
        return null;
    var n = Number(seed) || 0;
    return n > 0 ? pool[Math.floor(mulberry32(n)() * pool.length)] : pool[0];
}

function installed(items) {
    return (Array.isArray(items) ? items : []).filter(isInstalled);
}

function itemKey(item) {
    return item ? String(item.category || "") + ":" + String(item.id || "") : "";
}

function sortAlphabetical(items) {
    return (Array.isArray(items) ? items : []).slice().sort(function(a, b) {
        var an = String(a && (a.name || a.id) || "").toLocaleLowerCase();
        var bn = String(b && (b.name || b.id) || "").toLocaleLowerCase();
        var byName = an.localeCompare(bn);
        return byName || itemKey(a).localeCompare(itemKey(b));
    });
}

function collection(items, options) {
    var opts = options || {};
    var filtered = filter(items, {
        category: opts.categoryID || "",
        installedOnly: opts.view === "library" || opts.installedOnly === true,
        provider: opts.provider || "",
        pluginKind: opts.pluginKind || "",
        tag: opts.tag || "",
        topic: opts.topic || "",
        query: opts.query || ""
    });
    // Apps are many, so the best known come first; every other page is short
    // enough to list A to Z.
    if (opts.categoryID && opts.view !== "library")
        filtered = opts.categoryID === "apps" ? sortPopular(filtered) : sortAlphabetical(filtered);
    if (String(opts.query || "").trim() !== "")
        return rankSearch(filtered, opts.query);
    if (opts.view !== "library" && !opts.categoryID) {
        var seed = Number(opts.seed) || 0;
        var lead = featured(filtered, seed);
        if (!lead)
            return filtered;
        var rest = filtered.filter(function(item) { return itemKey(item) !== itemKey(lead); });
        return [lead].concat(seed > 0 ? shuffleSeeded(rest, seed) : rest);
    }
    return filtered;
}

// home: what the landing page shows, as item keys, so the caller can hold the
// layout still while the products themselves change (an install must not make a
// tile vanish under the pointer). Picks are something new wherever possible.
function home(items, seed) {
    var source = (Array.isArray(items) ? items : []).filter(function(x) { return !x.sourceError; });
    var keys = function(list) { return list.map(itemKey); };
    var isApp = function(x) { return x.category === "apps"; };
    // Among a few hundred apps, only the well known ones are worth the big spots.
    var picks = shuffleSeeded(eligiblePool(source).filter(function(x) { return !isApp(x) || popularity(x) <= 60; }), seed);
    picks = picks.concat(shuffleSeeded(source, seed).filter(function(x) { return picks.indexOf(x) < 0; })).slice(0, 5);
    var counts = {};
    source.forEach(function(x) { counts[x.category] = (counts[x.category] || 0) + 1; });
    // No window is wide enough for more than this in one row.
    var row = function(list) { return keys(list.slice(0, 24)); };
    var apps = sortPopular(source.filter(isApp));
    var shelves = [{ title: "Most popular", route: "apps", keys: row(apps.filter(function(x) { return !isInstalled(x); })) }];
    appTopics().forEach(function(topic) {
        shelves.push({
            title: topic.label,
            route: "apps:" + topic.key,
            keys: row(apps.filter(function(x) { return x.metadata && x.metadata.topic === topic.key; }))
        });
    });
    // A category too small to fill a row shares one with the others like it.
    var small = [];
    Object.keys(counts).forEach(function(category) {
        if (category === "apps")
            return;
        var own = source.filter(function(x) { return x.category === category; });
        if (own.length < 6)
            small = small.concat(own);
        else
            shelves.push({ title: String(own[0].categoryName || category), route: category, keys: row(own) });
    });
    shelves.push({ title: "Make it yours", route: "", keys: keys(small) });
    shelves.push({ title: "On this computer", route: "library", keys: row(apps.filter(isInstalled)) });
    return {
        slides: keys(picks.slice(0, 3)),
        tiles: keys(picks.slice(3)),
        shelves: shelves.filter(function(shelf) { return shelf.keys.length > 0; })
    };
}

// rankSearch: the closest names first, each product once. A package archive holds
// the same package in several repositories and splits most into -devel, -32bit
// and -dbg parts, which would otherwise bury the app the reader typed.
function rankSearch(items, query) {
    var q = String(query || "").trim().toLowerCase();
    var seen = {};
    return (Array.isArray(items) ? items : []).filter(function(item) {
        var key = itemKey(item);
        if (Object.prototype.hasOwnProperty.call(seen, key))
            return false;
        seen[key] = true;
        return true;
    }).map(function(item, index) {
        var id = String(item.id || "").toLowerCase();
        var name = displayName(item).toLowerCase();
        var score = name === q || id === q ? 0
                : name.indexOf(q) === 0 || id.indexOf(q) === 0 ? 1
                : name.split(/[\s._-]+/).some(function(w) { return w.indexOf(q) === 0; }) ? 2
                : name.indexOf(q) >= 0 || id.indexOf(q) >= 0 ? 3 : 4;
        if (score > 0 && /-(devel|dbg|32bit|libs|doc|headers|dkms)(-32bit)?$/.test(id))
            score += 5;
        return { item: item, index: index, score: score };
    }).sort(function(a, b) {
        return a.score - b.score || a.index - b.index;
    }).map(function(row) { return row.item; });
}

// A flatpak is named by a reverse-DNS id (org.signal.Signal); a package is not.
function isFlatpak(item) {
    return Boolean(item && item.category === "apps" && /^[A-Za-z][\w-]*(\.[\w-]+){2,}$/.test(String(item.id || "")));
}

// The catalogue writes the source into some names ("Signal (Flatpak)"); the
// window shows it on its own line instead, see sourceLabel.
function displayName(item) {
    var name = String(item && (item.name || item.id) || "");
    return name.replace(/\s*\(flatpak\)\s*$/i, "") || name;
}

function sourceLabel(item) {
    if (!item)
        return "";
    if (item.category === "apps")
        return isFlatpak(item) ? "Flathub" : "Void package";
    return String(item.categoryName || item.category || "");
}

// withDetails: the product with what `toren-store details` found out about it.
// The catalogue row stays in charge of state (installed, updates, version).
function withDetails(item, details) {
    if (!item || !details)
        return item;
    var out = {};
    Object.keys(item).forEach(function(key) { out[key] = item[key]; });
    ["description", "author", "license", "released", "size", "downloadSize", "verified"].forEach(function(key) {
        if (details[key])
            out[key] = details[key];
    });
    out.version = item.version || details.version || "";
    if (Array.isArray(details.screenshots) && details.screenshots.length > 0)
        out.screenshots = details.screenshots;
    var links = Array.isArray(details.links) ? details.links : [];
    var home = links.filter(function(link) { return link.kind === "homepage"; })[0];
    out.upstream = home ? home.url : (item.upstream || "");
    out.links = links.filter(function(link) { return link.kind !== "homepage" && linkLabel(link.kind) !== ""; });
    return out;
}

// What a project link is for, in the reader's words; "" for kinds not shown.
function linkLabel(kind) {
    var labels = {
        "help": "Help", "faq": "Questions and answers", "changelog": "What is new", "vcs-browser": "Source code",
        "bugtracker": "Report a problem", "contact": "Contact", "donation": "Donate",
        "translate": "Help translate", "contribute": "Get involved"
    };
    return Object.prototype.hasOwnProperty.call(labels, kind) ? labels[kind] : "";
}

// The Material symbol for a product that is not an app and so has no icon.
function kindSymbol(item) {
    var kinds = { plugins: "extension", barstyles: "toolbar", dockstyles: "dock_to_bottom", themes: "palette", colorschemes: "palette", rices: "palette", bundles: "package_2" };
    var category = String(item && item.category || "");
    return Object.prototype.hasOwnProperty.call(kinds, category) ? kinds[category] : "";
}

function selectionKey(items, requestedKey, fallbackIndex) {
    var source = Array.isArray(items) ? items : [];
    for (var i = 0; i < source.length; i++)
        if (itemKey(source[i]) === requestedKey)
            return requestedKey;
    if (source.length === 0)
        return "";
    var index = Math.max(0, Math.min(source.length - 1, Number(fallbackIndex || 0)));
    return itemKey(source[index]);
}

function categoryPlates(categories) {
    return (Array.isArray(categories) ? categories : []).map(function(category) {
        var copy = {};
        Object.keys(category).forEach(function(key) { copy[key] = category[key]; });
        return copy;
    });
}

function primaryAction(item) {
    if (isUnavailable(item))
        return unavailableLabel(item);
    if (isDownloadPaused(item))
        return "UNDER CONSTRUCTION";
    if (isTheme(item))
        return item.active ? "INSTALLED" : "APPLY";
    if (item && item.busy)
        return "INSTALLING";
    if (item && item.updateAvailable)
        return "UPDATE";
    if (item && Number(item.installedCount || 0) > 0 && Number(item.totalCount || 0) > Number(item.installedCount || 0))
        return "INSTALL " + String(Number(item.totalCount) - Number(item.installedCount)) + " ITEMS";
    return isInstalled(item) ? "INSTALLED" : "INSTALL";
}

// competingActionLabel names the running download when the action belongs to a
// different product, so a disabled button never reads as the product's own
// action stuck at INSTALL.
function competingActionLabel(busyKey, actionKey, installStage) {
    if (String(busyKey || "") === "" || String(busyKey) === String(actionKey || ""))
        return "";
    var stage = String(installStage || "").toUpperCase();
    if (stage.indexOf("REMOV") !== -1)
        return "REMOVING ANOTHER ITEM";
    if (stage.indexOf("ENABL") !== -1 || stage.indexOf("DISABL") !== -1)
        return "CHANGING ANOTHER ITEM";
    return "DOWNLOADING ANOTHER ITEM";
}

// AVAILABLE is the absence of state, so it never becomes a chip.
function statusTag(item) {
    var labels = statusLabels(item);
    return labels.length > 0 && labels[0] !== "AVAILABLE" ? labels[0] : "";
}

function initials(item, title) {
    var explicit = String(item && item.initials || "").trim();
    if (explicit !== "")
        return explicit.slice(0, 3).toUpperCase();
    var name = String(title || (item && (item.name || item.id)) || "").trim();
    var words = name.split(/\s+/);
    return (words.length > 1 ? words[0][0] + words[words.length - 1][0]
                             : name.slice(0, 2)).toUpperCase();
}

function secondaryAction(item) {
    return (item && item.hasSettings && isInstalled(item)) ? "OPEN IN SETTINGS" : "";
}

function sortCategories(categories) {
    var rank = { find: 0, wear: 1, extend: 2 };
    return (Array.isArray(categories) ? categories : []).map(function(category, index) {
        return { category: category, index: index };
    }).sort(function(a, b) {
        var ar = Object.prototype.hasOwnProperty.call(rank, a.category.group) ? rank[a.category.group] : 99;
        var br = Object.prototype.hasOwnProperty.call(rank, b.category.group) ? rank[b.category.group] : 99;
        return ar - br || a.index - b.index;
    }).map(function(row) { return row.category; });
}

if (typeof module !== "undefined" && module.exports)
    module.exports = { statusLabels, statusTag, initials, isInstalled, hasPicture, isTheme, isDownloadPaused, downloadPauseReason, isUnavailable, unavailableLabel, unavailableReason, pluginKind, searchText, matchesQuery, filter, groupSearch, featured, installed, itemKey, sortAlphabetical, collection, home, rankSearch, isFlatpak, displayName, sourceLabel, appTopics, topicSymbol, sortPopular, withDetails, linkLabel, kindSymbol, selectionKey, categoryPlates, primaryAction, competingActionLabel, secondaryAction, sortCategories, shuffleSeeded };
