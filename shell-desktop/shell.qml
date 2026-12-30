//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Remove two slashes below and adjust the value to change the UI scale
////@ pragma Env QT_SCALE_FACTOR=1

import "modules/common"
import "services"
import "panelFamilies"
import "toren"

import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    id: root

    // Stuff for every panel family
    ReloadPopup {}

    // Toren: answers `toren ipc call toren ...`, the calls Toren's keybindings
    // make, by driving this desktop's surfaces. The only change from upstream's
    // shell.qml.
    TorenBridge {}

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme()
        Hyprsunset.load()
        FirstRunExperience.load()
        ConflictKiller.load()
        Cliphist.refresh()
        Wallpapers.load()
        Updates.load()
    }


    // The boot logo stays on the screen until this file is there (cover/shell.qml).
    Timer {
        running: Config.ready
        interval: 150
        onTriggered: Quickshell.execDetached(["touch", Quickshell.env("XDG_RUNTIME_DIR") + "/toren-desktop-up"])
    }

    // Panel families
    property list<string> families: ["ii", "waffle"]
    function cyclePanelFamily() {
        const currentIndex = families.indexOf(Config.options.panelFamily)
        const nextIndex = (currentIndex + 1) % families.length
        Config.options.panelFamily = families[nextIndex]
    }

    component PanelFamilyLoader: LazyLoader {
        required property string identifier
        property bool extraCondition: true
        active: Config.ready && Config.options.panelFamily === identifier && extraCondition
    }
    
    PanelFamilyLoader {
        identifier: "ii"
        component: DesktopFamily {}
    }

    LazyLoader {
        id: waffle
        readonly property bool chosen: Config.ready && Config.options.panelFamily === "waffle"
        // By its path, in a folder nothing imports: Quickshell reads all that is
        // imported before it shows anything (scripts/waffle-qmldir.sh). And a loader
        // compiles a source as soon as it has one, so it gets it when it is chosen,
        // before it is made active: it does not look again afterwards.
        function choose() {
            if (chosen) source = "panelFamilies/waffle/WaffleFamily.qml";
            active = chosen;
        }
        onChosenChanged: choose()
        Component.onCompleted: choose()
    }


    // Shortcuts
    IpcHandler {
        target: "panelFamily"

        function cycle(): void {
            root.cyclePanelFamily()
        }
    }

    GlobalShortcut {
        name: "panelFamilyCycle"
        description: "Cycles panel family"

        onPressed: root.cyclePanelFamily()
    }
}

