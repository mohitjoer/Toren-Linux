pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: config

    property int blurRadius: 64
    property int mosaicBlock: 12
    property real zoomFactor: 2.0
    property bool copyOnSave: false
    property string saveDir: ""
    // what a recording hears: the laptop, and the microphone
    property bool recordSound: true
    property bool recordMic: false
    // Settings > General > Screenshots > Screenshot folder, used when none is chosen here
    property string desktopSaveDir: ""

    /**
     * Per-tool drawing style, keyed by tool id: { color, width, filled }. The
     * shell owns the live copy and writes it back through here so a chosen colour,
     * width or fill survives a restart. Stored as an object, serialised with the
     * rest of the settings.
     */
    property var toolStyle: ({})

    /** Fires once the settings file has been read so the shell can adopt toolStyle. */
    signal loaded()

    readonly property string dir: (Quickshell.env("XDG_CONFIG_HOME")
        || (Quickshell.env("HOME") + "/.config")) + "/toren"
    readonly property string path: dir + "/toren-shot.json"

    property bool dirReady: false
    property bool savePending: false

    /**
     * Persists the current settings to config.path as pretty JSON. atomicWrites
     * writes a temp file inside config.dir then renames it, so the directory
     * must already exist or the write fails silently. On the very first run the
     * dir is created asynchronously, so a save() that arrives before it lands is
     * deferred (savePending) and flushed from mkdir's onExited.
     */
    function save() {
        if (!config.dirReady) {
            config.savePending = true;
            mkdir.running = true;
            return;
        }
        flush();
    }

    function flush() {
        store.setText(JSON.stringify({
            blurRadius: config.blurRadius,
            mosaicBlock: config.mosaicBlock,
            zoomFactor: config.zoomFactor,
            copyOnSave: config.copyOnSave,
            saveDir: config.saveDir,
            recordSound: config.recordSound,
            recordMic: config.recordMic,
            toolStyle: config.toolStyle
        }, null, 2));
    }

    FileView {
        path: config.dir + "/desktop/config.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                var snip = JSON.parse(text()).screenSnip || {};
                config.desktopSaveDir = String(snip.savePath || "").replace(/^~(?=\/|$)/, Quickshell.env("HOME"));
            } catch (e) {}
        }
    }

    FileView {
        id: store
        path: config.path
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                var c = JSON.parse(text());
                if (typeof c.blurRadius === "number") config.blurRadius = c.blurRadius;
                if (typeof c.mosaicBlock === "number") config.mosaicBlock = c.mosaicBlock;
                if (typeof c.zoomFactor === "number") config.zoomFactor = c.zoomFactor;
                if (typeof c.copyOnSave === "boolean") config.copyOnSave = c.copyOnSave;
                if (typeof c.recordSound === "boolean") config.recordSound = c.recordSound;
                if (typeof c.recordMic === "boolean") config.recordMic = c.recordMic;
                if (typeof c.saveDir === "string") config.saveDir = c.saveDir;
                if (c.toolStyle && typeof c.toolStyle === "object") config.toolStyle = c.toolStyle;
            } catch (e) {
                console.log("toren-shot: config parse failed, using defaults: " + e);
            }
            config.loaded();
        }

        /**
         * First run has no toren-shot.json yet, so seed it with the current defaults
         * instead of letting the read surface as an error. Any other failure keeps
         * the in-memory defaults and still announces loaded() so the shell starts.
         */
        onLoadFailed: (error) => {
            if (error === FileViewError.FileNotFound) config.save();
            config.loaded();
        }
        onSaveFailed: (err) => console.log("toren-shot: config write failed: " + err)
    }

    Process {
        id: mkdir
        command: ["mkdir", "-p", config.dir]
        onExited: {
            config.dirReady = true;
            if (config.savePending) { config.savePending = false; config.flush(); }
        }
    }

    Component.onCompleted: mkdir.running = true
}
