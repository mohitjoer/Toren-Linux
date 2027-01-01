pragma Singleton

import qs.modules.common
import qs.toren
import QtQuick
import Quickshell
import Quickshell.Wayland

Singleton {
    id: root

    function isPinned(appId) {
        return Config.options.dock.pinnedApps.indexOf(appId) !== -1;
    }

    function togglePin(appId) {
        if (root.isPinned(appId)) {
            Config.options.dock.pinnedApps = Config.options.dock.pinnedApps.filter(id => id !== appId)
        } else {
            Config.options.dock.pinnedApps = Config.options.dock.pinnedApps.concat([appId])
        }
    }

    // The dock and the bar both show these apps and start them the same way.
    function entryFor(appId) {
        if (!appId || appId === "SEPARATOR") return null;
        let id = appId;
        let entry = DesktopEntries.byId(id) || DesktopEntries.heuristicLookup(id);
        if (entry) return entry;

        let idLower = id.toLowerCase();
        // File manager fallback (e.g. thunar on systems with nautilus/dolphin/pcmanfm)
        if (idLower.includes("thunar") || idLower.includes("file") || idLower.includes("fm") || idLower.includes("nautilus")) {
            for (let name of ["toren-yazi", "thunar", "org.gnome.Nautilus", "nautilus", "org.kde.dolphin", "pcmanfm"]) {
                let e = DesktopEntries.byId(name) || DesktopEntries.heuristicLookup(name);
                if (e) return e;
            }
        }
        // Browser fallback (e.g. brave on systems with chromium/firefox)
        if (idLower.includes("chromium") || idLower.includes("firefox") || idLower.includes("browser") || idLower.includes("web")) {
            for (let name of ["brave-browser", "com.brave.Browser", "chromium", "firefox", "google-chrome", "com.google.Chrome"]) {
                let e = DesktopEntries.byId(name) || DesktopEntries.heuristicLookup(name);
                if (e) return e;
            }
        }
        // Terminal fallback
        if (idLower.includes("ghostty") || idLower.includes("term") || idLower.includes("terminal")) {
            for (let name of ["com.mitchellh.ghostty", "ghostty", "kitty", "foot", "org.gnome.Ptyxis", "alacritty"]) {
                let e = DesktopEntries.byId(name) || DesktopEntries.heuristicLookup(name);
                if (e) return e;
            }
        }

        // Search by substring in DesktopEntries
        if (DesktopEntries?.applications?.values) {
            for (let app of DesktopEntries.applications.values) {
                let appIdLower = (app.id ?? "").toLowerCase();
                let appNameLower = (app.name ?? "").toLowerCase();
                if (appIdLower === idLower || appIdLower.includes(idLower) || appNameLower.includes(idLower)) {
                    return app;
                }
            }
        }
        return null;
    }

    // Apps start through Hyprland's exec, so they get the compositor's full
    // session environment (Wayland display, D-Bus, XDG_*): the shell itself
    // runs under a runit supervisor started before the compositor, and an app
    // it spawned directly could miss what a Wayland client needs.
    function shellQuote(arg) {
        return "'" + String(arg).replace(/'/g, "'\\''") + "'";
    }
    function hyprExec(argv) {
        const line = argv.map(root.shellQuote).join(" ");
        console.log("[dock] launching:", line);
        // Through HyprDispatch, never Hyprland.dispatch("exec ..."): Toren runs
        // Hyprland's Lua config (0.57+), where the old `exec` dispatcher text is
        // rejected and nothing starts. HyprDispatch turns it into
        // hl.dsp.exec_cmd(...), the same call Toren's own keybinds use.
        HyprDispatch.run("exec " + line);
    }

    function launch(appId, known) {
        const idLower = (appId ?? "").toLowerCase();

        // Standard desktop roles: launch via toren-app through Hyprland's exec
        // so the app gets the compositor's full session environment.
        if (idLower.includes("ghostty") || idLower.includes("terminal") || idLower.includes("term")) {
            root.hyprExec(["toren-app", "terminal"]);
            return;
        }

        if (idLower.includes("thunar") || idLower.includes("nautilus") || idLower.includes("file") || idLower.includes("fm")) {
            root.hyprExec(["toren-app", "files"]);
            return;
        }

        if (idLower.includes("chromium") || idLower.includes("firefox") || idLower.includes("browser") || idLower.includes("web")) {
            root.hyprExec(["toren-app", "browser"]);
            return;
        }

        if (idLower === "toren-store" || idLower.includes("store")) {
            root.hyprExec(["toren-store", "open", "discover"]);
            return;
        }

        // Generic apps: try desktop entry command via Hyprland exec first
        const entry = known || root.entryFor(appId);
        if (entry) {
            const command = entry.command ? Array.from(entry.command) : [];
            if (command.length > 0) {
                const fullCmd = entry.runInTerminal ? ["toren-app", "terminal", "--"].concat(command) : command;
                root.hyprExec(fullCmd);
                return;
            }
            try {
                entry.execute();
                return;
            } catch (e) {
                console.warn("[dock] entry.execute() failed:", e);
            }
        }

        // Fallback: direct execution
        if (appId) {
            root.hyprExec([appId]);
        } else {
            console.warn("[dock] nothing to launch: the button has no app id");
        }
    }

    property list<var> apps: {
        var map = new Map();

        // Pinned apps
        const pinnedApps = Config.options?.dock.pinnedApps ?? [];
        for (const appId of pinnedApps) {
            if (!map.has(appId.toLowerCase())) map.set(appId.toLowerCase(), ({
                pinned: true,
                toplevels: []
            }));
        }

        // Ignored apps
        const ignoredRegexStrings = Config.options?.dock.ignoredAppRegexes ?? [];
        const ignoredRegexes = ignoredRegexStrings.map(pattern => new RegExp(pattern, "i"));
        const hasPinned = map.size > 0;
        var separatorAdded = false;
        // Open windows
        for (const toplevel of ToplevelManager.toplevels.values) {
            if (ignoredRegexes.some(re => re.test(toplevel.appId))) continue;
            const key = toplevel.appId.toLowerCase();
            if (!map.has(key)) {
                if (hasPinned && !separatorAdded) {
                    map.set("SEPARATOR", { pinned: false, toplevels: [] });
                    separatorAdded = true;
                }
                map.set(key, ({
                    pinned: false,
                    toplevels: []
                }));
            }
            map.get(key).toplevels.push(toplevel);
        }

        var values = [];

        for (const [key, value] of map) {
            values.push(appEntryComp.createObject(null, { appId: key, toplevels: value.toplevels, pinned: value.pinned }));
        }

        return values;
    }

    component TaskbarAppEntry: QtObject {
        id: wrapper
        required property string appId
        required property list<var> toplevels
        required property bool pinned
    }
    Component {
        id: appEntryComp
        TaskbarAppEntry {}
    }
}
