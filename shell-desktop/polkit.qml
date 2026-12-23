//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.ii.polkit

// The password prompt for admin actions, in a process of its own. polkit takes an
// agent only from the login session it serves. The desktop runs as a user service,
// in turnstile's background session, so its own agent is refused; Hyprland starts
// this one (session/hyprland/autostart.lua) inside the graphical session.
ShellRoot {
    Polkit {}

    // The palette only. MaterialThemeLoader would also repaint the apps and
    // register the desktop's shortcuts a second time.
    FileView {
        path: Qt.resolvedUrl(Directories.generatedMaterialThemePath)
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let json;
            try {
                json = JSON.parse(text());
            } catch (e) {
                return;
            }
            for (const key in json)
                Appearance.m3colors["m3" + key.replace(/_([a-z])/g, g => g[1].toUpperCase())] = json[key];
            Appearance.m3colors.darkmode = Appearance.m3colors.m3background.hslLightness < 0.5;
        }
    }
}
