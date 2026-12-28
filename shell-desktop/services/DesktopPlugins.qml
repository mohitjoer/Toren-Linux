pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.PluginKit

/**
 * The plugins turned on for the wallpaper (docs/plugins.md, host desktopWidget).
 * Each has one service and one pluginApi here, shared by its tile on every
 * display. What is on, and where, is plugins.json: discover.sh reads it and
 * toren-plugins-place writes it.
 */
Singleton {
    id: root

    // The ids on the desktop. It changes only when a plugin comes or goes, so
    // moving a tile never rebuilds one.
    property var ids: []
    property var entries: ({})
    property var apis: ({})

    function place(id, args) {
        Quickshell.execDetached(["toren-plugins-place", id].concat(args.map(String)));
    }

    function settingsOf(id) {
        const entry = root.entries[id];
        const resolved = {};
        const schema = entry?.manifest?.metadata?.settings;
        for (const setting of (Array.isArray(schema) ? schema : []))
            resolved[setting.key] = setting.default;
        return Object.assign(resolved, entry?.placement?.settings ?? {});
    }

    function take(text) {
        let found;
        try {
            found = JSON.parse(text);
        } catch (e) {
            return; // keep what is on the desktop
        }
        const next = {};
        for (const entry of found) {
            const host = entry.placement.host ?? entry.manifest.defaults?.host;
            if (host === "desktopWidget" && entry.manifest.hosts?.includes("desktopWidget"))
                next[entry.id] = entry;
        }
        root.entries = next;
        const ids = Object.keys(next).sort();
        if (JSON.stringify(ids) !== JSON.stringify(root.ids))
            root.ids = ids;
    }

    Process {
        id: discover
        property bool again: false
        running: true
        command: ["bash", Quickshell.shellPath("../shell/plugins/discover.sh")]
        stdout: StdioCollector {
            onStreamFinished: root.take(text)
        }
        onExited: {
            if (again) {
                again = false;
                running = true;
            }
        }
    }

    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/toren/plugins.json"
        watchChanges: true
        printErrors: false
        onFileChanged: {
            reload();
            if (discover.running)
                discover.again = true;
            else
                discover.running = true;
        }
    }

    Instantiator {
        model: root.ids
        delegate: QtObject {
            id: api
            required property string modelData

            readonly property string pluginDir: root.entries[modelData]?.dir ?? ""
            readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/toren/plugins/" + modelData
            readonly property var pluginSettings: root.settingsOf(modelData)
            readonly property var mainInstance: service.item
            // A tile has no bar panel; these are here so shared views can call them.
            readonly property bool panelOpen: false
            function openPanel() {}
            function closePanel() {}
            function togglePanel() {}
            function saveSetting(key, value) {
                root.place(api.modelData, ["settings", JSON.stringify({ [key]: value })]);
            }

            // The service starts once its folder for files is there.
            property bool ready: false
            readonly property Process makeStateDir: Process {
                running: true
                command: ["mkdir", "-p", api.stateDir]
                onExited: api.ready = true
            }
            readonly property PluginObjectSlot service: PluginObjectSlot {
                source: {
                    const main = root.entries[api.modelData]?.manifest.entryPoints?.main;
                    return api.ready && main ? "file://" + api.pluginDir + "/" + main : "";
                }
                configure: item => item.pluginApi = api
            }
        }
        onObjectAdded: (index, object) => root.apis = Object.assign({}, root.apis, { [object.modelData]: object })
        onObjectRemoved: (index, object) => {
            const next = Object.assign({}, root.apis);
            delete next[object.modelData];
            root.apis = next;
        }
    }
}
