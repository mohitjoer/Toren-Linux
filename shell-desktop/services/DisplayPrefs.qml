pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Per-display switches from Settings > Displays ("Show bar", "Desktop widgets"),
 * kept by toren-shell in shell.json as displays.bar / displays.widgets, keyed by
 * output name. A display that is not listed shows both.
 */
Singleton {
    id: root

    property var bar: ({})
    property var widgets: ({})

    function showsBar(name) {
        return root.bar[name] !== false;
    }
    function showsWidgets(name) {
        return root.widgets[name] !== false;
    }

    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/toren/shell.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let displays = {};
            try {
                displays = JSON.parse(text()).displays ?? {};
            } catch (e) {
                return; // caught mid-write: the next change brings the whole file
            }
            // Assign only on a real change: a new object rebuilds every bar.
            if (JSON.stringify(displays.bar ?? {}) !== JSON.stringify(root.bar))
                root.bar = displays.bar ?? {};
            if (JSON.stringify(displays.widgets ?? {}) !== JSON.stringify(root.widgets))
                root.widgets = displays.widgets ?? {};
        }
    }
}
