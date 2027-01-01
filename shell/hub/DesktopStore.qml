import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui.Singletons
import "schema/DesktopShellPage.js" as DesktopShellSchema

// The default desktop's own settings (bar, dock, colours, clock,
// notifications, battery, night light), read from and written to the file that
// desktop reads, ~/.config/toren/desktop/config.json. The desktop watches that
// file and applies a change at once, so an edit here is written straight away
// rather than held for the action bar.
//
// The Hub holds one of these for the General and Appearance pages together:
// each writes the whole file, so two copies could undo each other's change.
//
// Only the keys the pages show are touched: the file is read whole, the one
// value set at its dotted path, and the whole file written back, so the rest
// of the desktop's settings stay as they were.
Item {
    id: store
    visible: false

    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
    readonly property string path: store.configHome + "/toren/desktop/config.json"

    // Rounded corners: kept outside config.json, in the file the GTK
    // stylesheets import (~/.config/gtk-N.0/toren-corners.css). It imports
    // Toren's square-corner rules, or holds a comment when the user wants
    // rounded corners. The desktop's panels and decoration.lua read it too. toren-session writes the rounded one at login
    // when the file is missing, so rounded is the default.
    property bool gtkRounded: true
    function cornersCss(v, rounded) {
        return rounded
            ? "/* Toren: rounded corners are on (Settings -> Appearance -> Style). */\n"
            : "@import url(\"file:///usr/share/toren/apps/gtk/sharp-gtk" + v + ".css\");\n";
    }
    function setGtkRounded(rounded) {
        Quickshell.execDetached(["mkdir", "-p", store.configHome + "/gtk-3.0", store.configHome + "/gtk-4.0"]);
        store.gtkRounded = rounded;
        gtk3Corners.setText(store.cornersCss(3, rounded));
        gtk4Corners.setText(store.cornersCss(4, rounded));
        var view = Object.assign({}, store.draft);
        view["toren.gtkRoundedCorners"] = rounded;
        store.draft = view;
    }

    // the file as last read, and the page's view of it (shown values, keyed by
    // the schema's dotted keys)
    property var doc: ({})
    property var draft: ({})
    readonly property var defaults: {
        var d = {};
        for (var i = 0; i < DesktopShellSchema.rows.length; i++) {
            var r = DesktopShellSchema.rows[i];
            d[r.key] = store.shown(r, r.def);
        }
        return d;
    }

    function rowFor(key) {
        for (var i = 0; i < DesktopShellSchema.rows.length; i++)
            if (DesktopShellSchema.rows[i].key === key) return DesktopShellSchema.rows[i];
        return null;
    }
    function getPath(o, key) {
        var parts = key.split(".");
        for (var i = 0; i < parts.length; i++) {
            if (o === null || o === undefined || typeof o !== "object") return undefined;
            o = o[parts[i]];
        }
        return o;
    }
    function setPath(o, key, v) {
        var parts = key.split(".");
        for (var i = 0; i < parts.length - 1; i++) {
            if (o[parts[i]] === null || typeof o[parts[i]] !== "object") o[parts[i]] = {};
            o = o[parts[i]];
        }
        o[parts[parts.length - 1]] = v;
    }
    // a stored value as the control shows it (a `map` row shows its label)
    function shown(r, stored) {
        if (!r.map) return stored;
        for (var label in r.map)
            if (r.map[label] === stored) return label;
        return stored;
    }
    // a shown value as the file stores it
    function stored(r, v) {
        if (r.map && r.map[v] !== undefined) return r.map[v];
        return v;
    }

    DamagedCopy { id: cfgCopy; of: store.path }
    DamagedCopy { id: widgetsCopy; of: widgetsFile.path }

    function adopt(text) {
        var d = cfgCopy.read(text);
        store.doc = d;
        var view = {};
        for (var i = 0; i < DesktopShellSchema.rows.length; i++) {
            var r = DesktopShellSchema.rows[i];
            if (r.store === "gtk-corners") { view[r.key] = store.gtkRounded; continue; }
            if (r.store === "action") continue;
            if (r.store === "bar-position" || r.store === "bar-design") { view[r.key] = store.barShown(r.store, d); continue; }
            if (r.store === "charge-limit") { view[r.key] = store.chargeLimit; continue; }
            if (r.store === "widgets") { view[r.key] = store.widgetShown(r); continue; }
            var v = store.getPath(d, r.key);
            view[r.key] = store.shown(r, v === undefined ? r.def : v);
        }
        store.draft = view;
    }

    function edit(key, v) {
        var r = store.rowFor(key);
        if (!r) return;
        store.writeFailure = "";
        if (r.store === "gtk-corners") { store.setGtkRounded(v === true); return; }
        if (r.store === "widgets") { store.setWidget(r, v); return; }
        if (r.store === "charge-limit") {
            // root writes it (toren power threshold); pkexec asks for the password
            if (setCharge.running) return;
            store.chargeError = "";
            setCharge.wanted = v;
            setCharge.command = ["pkexec", "toren", "power", "threshold", String(v)];
            setCharge.running = true;
            return;
        }
        if (r.store === "bar-position") {
            store.write(key, v, { "bar.vertical": v === "Left" || v === "Right", "bar.bottom": v === "Right" || v === "Bottom" });
            return;
        }
        if (r.store === "bar-design") {
            store.write(key, v, { "bar.design": v.toLowerCase() });
            return;
        }
        var values = {};
        values[key] = store.stored(r, v);
        store.write(key, v, values);
    }
    // The bar's position is two switches in the file, and a design that was never
    // picked follows the older "no boxes" one.
    function barShown(what, d) {
        if (what === "bar-design") {
            var design = store.getPath(d, "bar.design") || (store.getPath(d, "bar.borderless") ? "dock" : "pills");
            return design.charAt(0).toUpperCase() + design.slice(1);
        }
        var end = store.getPath(d, "bar.bottom") === true;
        return store.getPath(d, "bar.vertical") === true ? (end ? "Right" : "Left") : (end ? "Bottom" : "Top");
    }
    // Puts `values` (dotted key: stored value) in the file, and shows `v` on the row `key`.
    function write(key, v, values) {
        if (!cfgCopy.safe) return;
        Quickshell.execDetached(["mkdir", "-p", store.configHome + "/toren/desktop"]);
        var d = JSON.parse(JSON.stringify(store.doc));
        for (var path in values) store.setPath(d, path, values[path]);
        store.doc = d;
        var view = Object.assign({}, store.draft);
        view[key] = v;
        store.draft = view;
        store.pendingWriteText = JSON.stringify(d, null, 2) + "\n";
        cfgWriteTimer.restart();
    }

    property string pendingWriteText: ""
    function flushPendingWrite() {
        if (store.pendingWriteText !== "") {
            var out = store.pendingWriteText;
            store.pendingWriteText = "";
            cfg.setText(out);
        }
    }
    Timer {
        id: cfgWriteTimer
        interval: 80
        repeat: false
        onTriggered: store.flushPendingWrite()
    }
    Component.onDestruction: store.flushPendingWrite()

    FileView {
        id: cfg
        path: store.path
        blockLoading: true
        watchChanges: true
        printErrors: false
        atomicWrites: true
        onFileChanged: reload()
        onSaveFailed: error => store.writeFailed(cfg, error)
        onLoaded: {
            if (!cfgWriteTimer.running && store.pendingWriteText === "")
                store.adopt(text());
        }
        onLoadFailed: error => error == FileViewError.FileNotFound ? store.adopt("") : cfgCopy.unread(error)
    }

    FileView {
        id: gtk4Corners
        path: store.configHome + "/gtk-4.0/toren-corners.css"
        // the panels watch this file; the windows need telling
        onSaved: Quickshell.execDetached(["hyprctl", "reload"])
        onSaveFailed: error => store.writeFailed(gtk4Corners, error)
        blockLoading: true
        watchChanges: true
        printErrors: false
        atomicWrites: true
        onFileChanged: reload()
        onLoaded: {
            store.gtkRounded = text().indexOf("sharp-gtk") < 0;
            var view = Object.assign({}, store.draft);
            view["toren.gtkRoundedCorners"] = store.gtkRounded;
            store.draft = view;
        }
    }
    // The desktop clock: kept in ~/.config/toren/widgets.json, the file the
    // desktop's background reads it from. A row's key is "widgets.<field>";
    // only that field is written, so the file's other widgets stay as they were.
    property var widgetsDoc: ({})
    function widgetField(r) { return r.key.substring("widgets.".length); }
    function widgetShown(r) {
        var v = store.widgetsDoc[store.widgetField(r)];
        return store.shown(r, v === undefined ? r.def : v);
    }
    function setWidget(r, v) {
        if (!widgetsCopy.safe) return;
        Quickshell.execDetached(["mkdir", "-p", store.configHome + "/toren"]);
        var d = JSON.parse(JSON.stringify(store.widgetsDoc));
        d[store.widgetField(r)] = store.stored(r, v);
        store.widgetsDoc = d;
        widgetsFile.setText(JSON.stringify(d, null, 2) + "\n");
        var view = Object.assign({}, store.draft);
        view[r.key] = v;
        store.draft = view;
    }
    function adoptWidgets(text) {
        store.widgetsDoc = widgetsCopy.read(text);
        var view = Object.assign({}, store.draft);
        for (var i = 0; i < DesktopShellSchema.rows.length; i++) {
            var r = DesktopShellSchema.rows[i];
            if (r.store === "widgets") view[r.key] = store.widgetShown(r);
        }
        store.draft = view;
    }
    FileView {
        id: widgetsFile
        path: store.configHome + "/toren/widgets.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        atomicWrites: true
        onFileChanged: reload()
        onSaveFailed: error => store.writeFailed(widgetsFile, error)
        onLoaded: store.adoptWidgets(text())
        onLoadFailed: error => error == FileViewError.FileNotFound ? store.adoptWidgets("") : widgetsCopy.unread(error)
    }

    // The battery charge limit the user chose (toren power threshold), or 80,
    // Toren's default, when they have not.
    property int chargeLimit: 80
    FileView {
        id: chargeFile
        path: "/etc/toren/charge-limit"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: store.adoptCharge(parseInt(text().trim()))
        onLoadFailed: store.adoptCharge(NaN)
    }
    function adoptCharge(n) {
        store.chargeLimit = isNaN(n) ? 80 : n;
        var view = Object.assign({}, store.draft);
        view["toren.chargeLimit"] = store.chargeLimit;
        store.draft = view;
        // it ended well and the limit is still another one: a computer without
        // a limit to set says so on its output
        if (setCharge.done && setCharge.wanted !== store.chargeLimit)
            store.chargeError = chargeOut.text.trim().split("\n").pop();
        setCharge.done = false;
    }
    property string chargeError: ""
    Process {
        id: setCharge
        property int wanted: 0
        property bool done: false
        stdout: StdioCollector { id: chargeOut }
        stderr: StdioCollector { id: chargeErr }
        onExited: code => {
            // pkexec: 126 is a prompt the person closed, 127 one they failed
            if (code === 126 || code === 127) store.chargeError = I18n.tr("That needs an administrator's password.");
            else if (code !== 0) store.chargeError = chargeErr.text.trim().split("\n").pop().replace(/^toren power threshold: /, "") || I18n.tr("That did not work.");
            setCharge.done = code === 0;
            chargeFile.reload();   // show what holds
        }
    }

    // A settings file that could not be read or written: say so and show what it holds.
    property string writeFailure: ""
    readonly property string failure: store.writeFailure || cfgCopy.said || widgetsCopy.said
    function writeFailed(file, error) {
        store.writeFailure = file.path.replace(Quickshell.env("HOME"), "~") + ": " + FileViewError.toString(error);
        file.reload();
    }

    FileView {
        id: gtk3Corners
        path: store.configHome + "/gtk-3.0/toren-corners.css"
        printErrors: false
        atomicWrites: true
    }
}
