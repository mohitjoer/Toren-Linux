// The panels that are not on the screen after login (DesktopFamily.qml).
import QtQuick
import Quickshell

import qs.modules.common
import qs.modules.ii.calendarPopup
import qs.modules.ii.cheatsheet
import qs.modules.ii.clipboard
import qs.modules.ii.lock
import qs.modules.ii.mediaControls
import qs.modules.ii.onScreenDisplay
import qs.modules.ii.onScreenKeyboard
import qs.modules.ii.overview
import qs.modules.ii.polkit
import qs.modules.ii.regionSelector
import qs.modules.ii.screenTranslator
import qs.modules.ii.screensaver
import qs.modules.ii.sessionScreen
import qs.modules.ii.sidebarRight
import qs.modules.ii.overlay
import qs.modules.ii.wallpaperSelector

Scope {
    PanelLoader { component: CalendarPopup {} }
    PanelLoader { component: Cheatsheet {} }
    PanelLoader { component: ClipboardPanel {} }
    PanelLoader { component: Lock {} }
    PanelLoader { component: MediaControls {} }
    PanelLoader { component: OnScreenDisplay {} }
    PanelLoader { component: OnScreenKeyboard {} }
    PanelLoader { component: Overlay {} }
    PanelLoader { component: Overview {} }
    PanelLoader { component: Polkit {} }
    PanelLoader { component: RegionSelector {} }
    PanelLoader { component: ScreenTranslator {} }
    PanelLoader { component: Screensaver {} }
    PanelLoader { component: SessionScreen {} }
    PanelLoader { component: SidebarRight {} }
    PanelLoader { component: WallpaperSelector {} }
}
