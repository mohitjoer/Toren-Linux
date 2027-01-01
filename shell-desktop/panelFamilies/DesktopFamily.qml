// Toren: The desktop's panels without
// the left sidebar (its AI chat and anime browser are not part of Toren).
//
// Here is what is on the screen after login. The panels that wait for a key or a
// click are in LaterPanels.qml, which loads once these are up.
import QtQuick
import Quickshell

import qs.modules.common
import qs.modules.ii.background
import qs.modules.ii.bar
import qs.modules.ii.dock
import qs.modules.ii.notificationPopup
import qs.modules.ii.screenCorners
import qs.modules.ii.verticalBar

Scope {
    PanelLoader { extraCondition: !Config.options.bar.vertical; component: Bar {} }
    PanelLoader { component: Background {} }
    PanelLoader { extraCondition: Config.options.dock.enable; component: Dock {} }
    PanelLoader { component: NotificationPopup {} }
    PanelLoader { extraCondition: Config.options.appearance.fakeScreenRounding !== 0; component: ScreenCorners {} }
    PanelLoader { extraCondition: Config.options.bar.vertical; component: VerticalBar {} }
    PanelLoader { extraCondition: Config.options.bar.frame && Config.options.bar.cornerStyle !== 1; component: ScreenFrame {} }

    // Opened before it is there, a panel shows as soon as it is: what is open is
    // kept in GlobalStates.
    Timer {
        running: Config.ready
        interval: 250
        onTriggered: {
            // A loader compiles its source as soon as it has one
            later.source = "LaterPanels.qml";
            later.loading = true;
        }
    }
    LazyLoader { id: later }
}
