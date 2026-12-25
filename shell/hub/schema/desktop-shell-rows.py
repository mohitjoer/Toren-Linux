#!/usr/bin/env python3
"""Regenerate shell/hub/schema/DesktopShellPage.js from the desktop's Config.qml.

Usage: python3 shell/hub/schema/desktop-shell-rows.py > shell/hub/schema/DesktopShellPage.js
"""
import json
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
CONFIG = os.path.join(ROOT, "shell-desktop", "modules", "common", "Config.qml")


def read_keys(path):
    """Every leaf option in Config.qml: dotted path -> type, default, note."""
    src = open(path).read().splitlines()
    stack=[]; out={}
    for line in src:
        s=line.strip()
        if not s or s.startswith("//"):
            continue  # a blank or comment line says nothing about nesting
        m=re.match(r'property JsonObject (\w+): JsonObject \{',s)
        ind=len(line)-len(line.lstrip())
        while stack and stack[-1][1]>=ind: stack.pop()
        if m:
            stack.append((m.group(1),ind)); continue
        m=re.match(r'property (bool|int|real|string|list<string>|var) (\w+): ("(?:[^"\\]|\\.)*"|[^/]+?)\s*(//\s*(.*))?$',s)
        if m and stack:
            dotted=".".join(n for n,_ in stack if n!="options")+"."+m.group(2)
            out[dotted]={"type":m.group(1),"def":m.group(3).strip(),"note":(m.group(5) or "").strip()}
    return out


keys = read_keys(CONFIG)
R = []
def row(tab, group, key, ctl, label, desc, **kw):
    if "store" in kw:
        # kept outside the desktop's config.json; the page reads and writes it
        r = {"tab": tab, "group": group, "key": key, "ctl": ctl, "label": label, "desc": desc}
        r.update(kw); R.append(r); return
    assert key in keys, key
    d = keys[key]["def"]
    t = keys[key]["type"]
    if t == "bool": dv = d == "true"
    elif t in ("int", "real"): dv = float(d) if "." in d else int(d)
    else:
        try:
            dv = json.loads(d)
        except ValueError:
            dv = ""  # an expression (e.g. a directory), not a literal
    r = {"tab": tab, "group": group, "key": key, "ctl": ctl, "label": label, "desc": desc, "def": dv}
    r.update(kw); R.append(r)

row("Bar & dock", "POSITION", "bar.bottom", "sw", "Bar at the bottom", "Moves the bar from the top edge to the bottom edge")
row("Bar & dock", "POSITION", "bar.autoHide.enable", "sw", "Hide the bar", "The bar slides away and comes back when the pointer reaches its edge")
row("Bar & dock", "SHAPE", "bar.cornerStyle", "seg", "Bar silhouette & corners", "Hug: the bar meets the screen corners. Float: a raised strip. Rect: a flat rectangle",
    opts=["Hug", "Float", "Rect"], map={"Hug": 0, "Float": 1, "Rect": 2})
row("Bar & dock", "SHAPE", "bar.floatStyleShadow", "sw", "Shadow", "A shadow under the bar when its shape is Float")

row("Bar & dock", "DOCK", "dock.enable", "sw", "Dock", "The app dock at the bottom of the screen")
row("Bar & dock", "DOCK", "dock.pinnedOnStartup", "sw", "Always show", "Keeps the dock on screen instead of hiding it while a window is focused")
row("Bar & dock", "DOCK", "dock.monochromeIcons", "sw", "Monochrome icons", "Tints the dock's icons to the colour scheme")
row("Style", "TRANSPARENCY", "appearance.transparency.enable", "sw", "Transparency", "Lets the wallpaper show through panels and menus")

row("Theme", "COLOURS", "appearance.palette.type", "seg", "Colour scheme", "How colours are taken from the wallpaper",
    opts=["Auto", "Tonal", "Neutral", "Vibrant", "Expressive", "Monochrome"],
    map={"Auto": "auto", "Tonal": "scheme-tonal-spot", "Neutral": "scheme-neutral", "Vibrant": "scheme-rainbow",
         "Expressive": "scheme-expressive", "Monochrome": "scheme-monochrome"})
row("Style", "SCREEN", "appearance.fakeScreenRounding", "seg", "Rounded screen corners", "Draws rounded corners over the screen's edges",
    opts=["Off", "Always", "Not fullscreen"], map={"Off": 0, "Always": 1, "Not fullscreen": 2})
row("Style", "CORNERS", "toren.gtkRoundedCorners", "sw", "Rounded corners",
    "Windows, panels, menus and apps. Off makes them all square. Apps already open change when reopened",
    store="gtk-corners", **{"def": False})

row("Clock & light", "BAR CLOCK", "time.format", "seg", "Time format", "How the bar and lock screen show the time",
    opts=["24-hour", "12-hour"], map={"24-hour": "hh:mm", "12-hour": "h:mm ap"})
row("Clock & light", "BAR CLOCK", "time.secondPrecision", "sw", "Seconds", "Shows seconds in the clock")

row("Popups & sound", "POPUPS", "notifications.timeout", "step", "Notification time", "How long a notification stays on screen", unit="ms", **{"from": 1000, "to": 30000})
row("Popups & sound", "POPUPS", "osd.timeout", "step", "Volume and brightness popup", "How long the volume or brightness popup stays", unit="ms", **{"from": 500, "to": 5000})


row("Battery", "WARNINGS", "battery.low", "step", "Low battery warning", "Warns when the battery falls to this level", unit="%", **{"from": 5, "to": 50})
row("Battery", "WARNINGS", "battery.critical", "step", "Critical battery warning", "Warns again at this level", unit="%", **{"from": 1, "to": 20})
row("Battery", "WARNINGS", "sounds.battery", "sw", "Warning sound", "Plays a sound with the battery warnings")
row("Battery", "SUSPEND", "battery.automaticSuspend", "sw", "Suspend when empty", "Suspends the computer when the battery is nearly empty")

row("Clock & light", "NIGHT LIGHT", "light.night.automatic", "sw", "Night light on a schedule", "Warms the screen colours between the times below")
row("Clock & light", "NIGHT LIGHT", "light.night.from", "text", "From", "24-hour time", eg="19:00")
row("Clock & light", "NIGHT LIGHT", "light.night.to", "text", "To", "24-hour time", eg="06:30")
row("Clock & light", "NIGHT LIGHT", "light.night.colorTemperature", "step", "Warmth", "Lower is warmer", unit="K", **{"from": 2500, "to": 6500})

row("Alerts & sound", "VOLUME", "audio.protection.enable", "sw", "Limit volume jumps", "Stops the volume from jumping up suddenly")

# Moved from the desktop's own Settings app (shell-desktop/settings.qml), so
# the Hub is the only settings panel.
row("Bar & dock", "SHAPE", "bar.borderless", "sw", "Plain items", "Draws the bar's items without the boxes that group them")
row("Bar & dock", "INDICATORS", "bar.indicators.notifications.showUnreadCount", "sw", "Unread count", "Shows how many notifications are waiting")
row("Bar & dock", "INDICATORS", "bar.tooltips.clickToShow", "sw", "Tooltips on click", "Shows the bar's tooltips on click instead of on hover")
row("Bar & dock", "TRAY", "tray.monochromeIcons", "sw", "Monochrome tray icons", "Tints the tray's app icons to the colour scheme")

row("Basics", "WALLPAPER", "toren.wallpaperPicker", "action", "Wallpaper", "Pick the wallpaper; the colours follow it",
    store="action", actionLabel="Choose", run=["toren-wallpaper", "wallpaper", "ui"])
row("Theme", "WALLPAPER COLOURS", "appearance.wallpaperTheming.enableAppsAndShell", "sw", "Desktop and GTK apps", "Take their colours from the wallpaper")
row("Theme", "WALLPAPER COLOURS", "appearance.wallpaperTheming.enableQtApps", "sw", "Qt apps", "Take their colours from the wallpaper")
row("Theme", "WALLPAPER COLOURS", "appearance.wallpaperTheming.enableTerminal", "sw", "Terminal", "Takes its colours from the wallpaper")
row("Style", "BACKGROUND", "background.parallax.enableWorkspace", "sw", "Parallax on workspaces", "The wallpaper slides a little as you change workspace")
row("Style", "BACKGROUND", "background.parallax.workspaceZoom", "slid", "Parallax zoom", "How much the wallpaper is enlarged to slide", **{"lo": 1.0, "hi": 1.5})
row("Style", "OVERVIEW", "overview.scale", "slid", "Overview size", "Each workspace's size in the overview, against the screen", **{"lo": 0.1, "hi": 0.4})
row("Style", "OVERVIEW", "overview.centerIcons", "sw", "Centred app icons", "Draws each window's app icon in its middle")

row("Tools", "SCREENSHOTS", "screenSnip.savePath", "text", "Screenshot folder", "Where screenshots are saved. Empty: the Print key uses Pictures/Screenshots, and the bar's button only copies", eg="~/Pictures/Screenshots")
row("Screenshots", "SELECTION", "regionSelector.targetRegions.windows", "sw", "Snap to windows", "The region selector offers whole windows")
row("Screenshots", "SELECTION", "regionSelector.targetRegions.layers", "sw", "Snap to panels", "The region selector offers the bar and other panels")
row("Screenshots", "SELECTION", "regionSelector.rect.showAimLines", "sw", "Aim lines", "Guide lines across the screen while selecting")
row("Tools", "SEARCH", "search.engineBaseUrl", "text", "Web search", "The address a web search opens; the query is added at the end", eg="https://duckduckgo.com/?q=")
row("Tools", "SEARCH", "search.sloppy", "sw", "Forgiving search", "Finds apps even with typos (slower on many apps)")
row("Tools", "SEARCH PREFIXES", "search.prefix.app", "text", "Apps", "Type this first to search only apps", eg=">")
row("Tools", "SEARCH PREFIXES", "search.prefix.clipboard", "text", "Clipboard", "Type this first to search the clipboard", eg=";")
row("Tools", "SEARCH PREFIXES", "search.prefix.emojis", "text", "Emoji", "Type this first to search emoji", eg=":")
row("Tools", "SEARCH PREFIXES", "search.prefix.math", "text", "Calculator", "Type this first to calculate", eg="=")
row("Tools", "SEARCH PREFIXES", "search.prefix.shellCommand", "text", "Command", "Type this first to run a shell command", eg="$")
row("Tools", "SEARCH PREFIXES", "search.prefix.webSearch", "text", "Web", "Type this first to search the web", eg="?")

# The lock screen has a page of its own: pages/LockscreenPage.qml.

row("Alerts & sound", "NOTIFICATIONS", "notifications.forceMonitor.enable", "sw", "One screen only", "Shows notifications on the screen named below")
row("Alerts & sound", "NOTIFICATIONS", "notifications.forceMonitor.name", "text", "Screen", "The screen's name, as Displays lists it", eg="eDP-1")
row("Battery", "CHARGING", "toren.chargeLimit", "step", "Charge limit",
    "Stops charging at this level to keep the battery healthy; kept across reboots. Asks for your password",
    store="charge-limit", unit="%", **{"from": 50, "to": 100, "def": 80})
row("Battery", "WARNINGS", "battery.full", "step", "Full battery notice", "Tells you when the battery reaches this level (101 = never)", unit="%", **{"from": 50, "to": 101})
row("Battery", "SUSPEND", "battery.suspend", "step", "Suspend at", "The level at which the computer suspends", unit="%", **{"from": 1, "to": 15})
row("Alerts & sound", "VOLUME", "audio.protection.maxAllowedIncrease", "step", "Largest jump", "The most the volume can rise in one step", unit="%", **{"from": 1, "to": 50})
row("Alerts & sound", "VOLUME", "audio.protection.maxAllowed", "step", "Highest volume", "The volume never goes above this", unit="%", **{"from": 10, "to": 150})
row("Bar & dock", "USAGE", "resources.updateInterval", "step", "Resource refresh", "How often CPU and memory are read for the bar", unit="ms", **{"from": 1000, "to": 10000})

# Features the desktop has that had no control (settings audit).
row("Bar & dock", "POSITION", "bar.vertical", "sw", "Vertical bar", "Stands the bar on the left edge, or the right with Bar at the bottom on")
row("Bar & dock", "SHAPE", "bar.showBackground", "sw", "Bar background", "Off leaves the bar's items floating on the wallpaper")
row("Bar & dock", "POSITION", "bar.autoHide.pushWindows", "sw", "Make room for the hidden bar", "Windows move aside when the hidden bar comes back")
row("Bar & dock", "POSITION", "bar.autoHide.showWhenPressingSuper.enable", "sw", "Show while holding Super", "The hidden bar comes back while the Super key is held")
row("Bar & dock", "TRAY", "tray.filterPassive", "sw", "Hide idle tray icons", "Hides tray icons of apps that say they have nothing to show")

row("Clock & light", "DESKTOP CLOCK", "widgets.clockEnabled", "sw", "Clock on the desktop", "Draws a clock on the wallpaper", store="widgets", **{"def": True})
row("Clock & light", "DESKTOP CLOCK", "widgets.clock24h", "sw", "24-hour", "Shows 14:30 rather than 2:30", store="widgets", **{"def": True})
row("Clock & light", "DESKTOP CLOCK", "widgets.clockSeconds", "sw", "Seconds", "Adds seconds to the desktop clock", store="widgets", **{"def": False})
row("Clock & light", "DESKTOP CLOCK", "widgets.dateShow", "sw", "Date", "Shows today's date under the time", store="widgets", **{"def": True})
row("Clock & light", "DESKTOP CLOCK", "widgets.clockAccent", "seg", "Colour", "Wallpaper follows the colour scheme; Mono stays grey", store="widgets",
    opts=["Wallpaper", "Toren", "Mono"], map={"Wallpaper": "palette", "Toren": "brand", "Mono": "mono"}, **{"def": "palette"})
row("Clock & light", "DESKTOP CLOCK", "widgets.clockScale", "slid", "Size", "Scales the desktop clock", store="widgets", **{"lo": 0.5, "hi": 2.0, "def": 1.0})
row("Clock & light", "DESKTOP CLOCK", "widgets.clockAnchor", "chips", "Position", "Where the desktop clock sits", store="widgets",
    opts=['Top left', 'Top', 'Top right', 'Left', 'Centre', 'Right', 'Bottom left', 'Bottom', 'Bottom right'], map={'Top left': 'top-left', 'Top': 'top', 'Top right': 'top-right', 'Left': 'left', 'Centre': 'center', 'Right': 'right', 'Bottom left': 'bottom-left', 'Bottom': 'bottom', 'Bottom right': 'bottom-right'}, **{"def": "top-left"})
row("Style", "TRANSPARENCY", "appearance.transparency.automatic", "sw", "Automatic transparency", "Picks how see-through panels are from the wallpaper's brightness")

row("Side panels", "SCREEN CORNERS", "sidebar.cornerOpen.enable", "sw", "Open from screen corners", "Clicking a top corner opens that side's sidebar. Turn on Rounded screen corners in Style first")
row("Side panels", "SCREEN CORNERS", "sidebar.cornerOpen.clickless", "sw", "Open on hover", "Opens the sidebar when the pointer reaches the corner, without a click")
row("Side panels", "QUICK SETTINGS", "sidebar.quickToggles.style", "seg", "Quick settings layout", "Tiles of different sizes, or a row of round buttons",
    opts=["Tiles", "Classic"], map={"Tiles": "android", "Classic": "classic"})
row("Side panels", "QUICK SETTINGS", "sidebar.quickSliders.enable", "sw", "Quick sliders", "Volume and brightness sliders in the right sidebar")

row("Clock & light", "BRIGHT SCREENS", "light.antiFlashbang.enable", "sw", "Dim bright screens", "Darkens very bright windows a little so a white page does not dazzle at night")
row("Input & apps", "INPUT", "interactions.scrolling.fasterTouchpadScroll", "sw", "Faster touchpad scrolling", "Scrolls further per swipe in the desktop's panels")

# Second settings audit: Config.qml keys the desktop reads that still had no
# control. Every key below was checked to be read in shell-desktop (a key
# nothing reads — windows.showTitlebar, appearance.palette.accentColor —
# gets no control, however tidy the list looks without it).
row("Bar & dock", "POSITION", "bar.autoHide.hoverRegionWidth", "step", "Reveal strip width", "How close the pointer must be to the edge to reveal the hidden bar", unit="px", **{"from": 1, "to": 10})
row("Bar & dock", "POSITION", "bar.autoHide.showWhenPressingSuper.delay", "step", "Super hold delay", "How long Super is held before the hidden bar appears", unit="ms", **{"from": 0, "to": 1000})
row("Bar & dock", "USAGE", "bar.resources.cpuWarningThreshold", "step", "CPU warning", "Warns in the resources popup above this load", unit="%", **{"from": 50, "to": 100})
row("Bar & dock", "USAGE", "bar.resources.memoryWarningThreshold", "step", "Memory warning", "Warns in the resources popup above this use", unit="%", **{"from": 50, "to": 100})
row("Bar & dock", "USAGE", "bar.resources.swapWarningThreshold", "step", "Swap warning", "Warns in the resources popup above this use", unit="%", **{"from": 50, "to": 100})
row("Bar & dock", "TRAY", "tray.showItemId", "sw", "Show tray item ids", "Adds each tray item's id to its tooltip")
row("Bar & dock", "TRAY", "tray.invertPinnedItems", "sw", "Invert pinned tray items", "Makes the pinned list a blocklist instead of a whitelist")

row("Style", "BACKGROUND", "appearance.extraBackgroundTint", "sw", "Tinted layers", "Tints the desktop's background layers toward the accent colour")
row("Style", "BACKGROUND", "background.hideWhenFullscreen", "sw", "Hide widgets over fullscreen apps", "Hides the wallpaper widgets while a fullscreen app is up")
row("Style", "TRANSPARENCY", "appearance.transparency.backgroundTransparency", "slid", "Wallpaper transparency", "How see-through the wallpaper layer is", **{"lo": 0, "hi": 1})
row("Style", "TRANSPARENCY", "appearance.transparency.contentTransparency", "slid", "Panel transparency", "How see-through panels and menus are", **{"lo": 0, "hi": 1})
row("Clock & light", "BAR CLOCK", "time.shortDateFormat", "text", "Short date", "The date on the vertical bar; dd is the day and MM the month", eg="dd/MM")
row("Tools", "SEARCH", "search.prefix.action", "text", "Actions", "Type this first to search desktop actions", eg="/")
row("Tools", "SEARCH", "search.prefix.showDefaultActionsWithoutPrefix", "sw", "Actions without a prefix", "Lists desktop actions in plain search too")
row("Tools", "SEARCH", "search.nonAppResultDelay", "step", "Result delay", "How long search waits before showing non-app results", unit="ms", **{"from": 0, "to": 500})
row("Tools", "SEARCH", "search.excludedSites", "multi", "Excluded sites", "Sites web search never opens")
row("Screenshots", "SELECTION", "regionSelector.targetRegions.showLabel", "sw", "Label regions", "Names the region being selected")
row("Screenshots", "SELECTION", "regionSelector.targetRegions.opacity", "slid", "Region shade", "How dark the area outside the selection is", **{"lo": 0, "hi": 1})
row("Screenshots", "SELECTION", "regionSelector.targetRegions.selectionPadding", "step", "Selection padding", "Gap kept around a whole-window selection", unit="px", **{"from": 0, "to": 20})
row("Screenshots", "CIRCLE", "regionSelector.circle.padding", "step", "Circle padding", "Gap around a circular selection", unit="px", **{"from": 0, "to": 40})
row("Screenshots", "CIRCLE", "regionSelector.circle.strokeWidth", "step", "Circle outline", "Thickness of a circular selection's outline", unit="px", **{"from": 1, "to": 20})
row("Side panels", "SCREEN CORNERS", "sidebar.cornerOpen.bottom", "sw", "Bottom corners open sidebars too", "The bottom corners open the sidebars like the top ones")
row("Side panels", "SCREEN CORNERS", "sidebar.cornerOpen.cornerRegionWidth", "step", "Corner width", "How wide a screen corner's clickable area is", unit="px", **{"from": 50, "to": 500})
row("Side panels", "SCREEN CORNERS", "sidebar.cornerOpen.cornerRegionHeight", "step", "Corner height", "How tall a screen corner's clickable area is", unit="px", **{"from": 1, "to": 20})
row("Side panels", "SCREEN CORNERS", "sidebar.cornerOpen.visualize", "sw", "Show corner hints", "Marks the corners that open sidebars")
row("Side panels", "SCREEN CORNERS", "sidebar.cornerOpen.clicklessCornerEnd", "sw", "Open at the very edge", "Pushing the pointer against the screen edge at a corner opens the sidebar")
row("Side panels", "SCREEN CORNERS", "sidebar.cornerOpen.valueScroll", "sw", "Scroll on corners", "Scrolling over a left corner changes brightness, over a right corner the volume")
row("Side panels", "QUICK SETTINGS", "sidebar.quickSliders.showMic", "sw", "Microphone slider", "Shows the microphone slider in quick settings")
row("Side panels", "QUICK SETTINGS", "sidebar.quickSliders.showVolume", "sw", "Volume slider", "Shows the volume slider in quick settings")
row("Side panels", "QUICK SETTINGS", "sidebar.quickSliders.showBrightness", "sw", "Brightness slider", "Shows the brightness slider in quick settings")

row("Popups & sound", "SOUND", "sounds.theme", "text", "Sound theme", "The freedesktop sound theme the desktop plays", eg="freedesktop")
row("Input & apps", "APPS", "apps.terminal", "text", "Terminal", "The terminal shortcuts and shell actions open", eg="kitty -1")
row("Input & apps", "INPUT", "osk.layout", "text", "On-screen keyboard layout", "The keyboard layout the on-screen keyboard starts with", eg="qwerty_full")
row("Input & apps", "INPUT", "osk.pinnedOnStartup", "sw", "Pin the on-screen keyboard", "Shows the on-screen keyboard at login")
row("Input & apps", "INPUT", "interactions.scrolling.mouseScrollDeltaThreshold", "step", "Mouse scroll threshold", "The smallest wheel step treated as a mouse scroll", **{"from": 1, "to": 500})
row("Input & apps", "INPUT", "interactions.scrolling.mouseScrollFactor", "step", "Mouse scroll speed", "How far a mouse wheel step scrolls in the desktop's panels", **{"from": 1, "to": 500})
row("Input & apps", "INPUT", "interactions.scrolling.touchpadScrollFactor", "step", "Touchpad scroll speed", "How far a touchpad scroll moves in the desktop's panels", **{"from": 1, "to": 1000})
row("Input & apps", "INPUT", "interactions.deadPixelWorkaround.enable", "sw", "Dead-pixel workaround", "Keeps a margin off the very edge of the screen for the corner gestures")
row("Bar & dock", "USAGE", "resources.historyLength", "step", "Graph history", "How many samples the resource graphs keep", **{"from": 10, "to": 600})

# Rows that only act while another setting is on: hidden until it is, so the
# page never offers a control that does nothing. Values are as the page shows
# them (a mapped row's label, not what the file stores).
CORNERS = {"appearance.fakeScreenRounding": ["Always", "Not fullscreen"], "sidebar.cornerOpen.enable": [True]}
WHEN = {
    "bar.floatStyleShadow": {"bar.cornerStyle": ["Float"]},
    "bar.autoHide.pushWindows": {"bar.autoHide.enable": [True]},
    "bar.autoHide.showWhenPressingSuper.enable": {"bar.autoHide.enable": [True]},
    "bar.autoHide.showWhenPressingSuper.delay": {"bar.autoHide.enable": [True], "bar.autoHide.showWhenPressingSuper.enable": [True]},
    "bar.autoHide.hoverRegionWidth": {"bar.autoHide.enable": [True]},
    "dock.pinnedOnStartup": {"dock.enable": [True]},
    "dock.monochromeIcons": {"dock.enable": [True]},
    "appearance.transparency.automatic": {"appearance.transparency.enable": [True]},
    "appearance.transparency.backgroundTransparency": {"appearance.transparency.enable": [True], "appearance.transparency.automatic": [False]},
    "appearance.transparency.contentTransparency": {"appearance.transparency.enable": [True], "appearance.transparency.automatic": [False]},
    "background.parallax.workspaceZoom": {"background.parallax.enableWorkspace": [True]},
    "light.night.from": {"light.night.automatic": [True]},
    "light.night.to": {"light.night.automatic": [True]},
    "time.shortDateFormat": {"bar.vertical": [True]},
    "notifications.forceMonitor.name": {"notifications.forceMonitor.enable": [True]},
    "battery.suspend": {"battery.automaticSuspend": [True]},
    "audio.protection.maxAllowedIncrease": {"audio.protection.enable": [True]},
    "audio.protection.maxAllowed": {"audio.protection.enable": [True]},
    "interactions.scrolling.mouseScrollDeltaThreshold": {"interactions.scrolling.fasterTouchpadScroll": [True]},
    "interactions.scrolling.mouseScrollFactor": {"interactions.scrolling.fasterTouchpadScroll": [True]},
    "interactions.scrolling.touchpadScrollFactor": {"interactions.scrolling.fasterTouchpadScroll": [True]},
    "sidebar.quickSliders.showMic": {"sidebar.quickSliders.enable": [True]},
    "sidebar.quickSliders.showVolume": {"sidebar.quickSliders.enable": [True]},
    "sidebar.quickSliders.showBrightness": {"sidebar.quickSliders.enable": [True]},
}
for k in ("clickless", "bottom", "cornerRegionWidth", "cornerRegionHeight", "visualize", "clicklessCornerEnd", "valueScroll"):
    WHEN["sidebar.cornerOpen." + k] = CORNERS
for k in ("clock24h", "clockSeconds", "dateShow", "clockAccent", "clockScale", "clockAnchor"):
    WHEN["widgets." + k] = {"widgets.clockEnabled": [True]}
shown = {r["key"] for r in R}
for k, w in WHEN.items():
    assert k in shown and set(w) <= shown, k
for r in R:
    if r["key"] in WHEN:
        r["when"] = WHEN[r["key"]]

# The page each tab is on, by the page's section key, and the tabs' order.
# General ("global") has the everyday settings, Appearance ("desktop-shell",
# in Toren Tweaks) how the desktop looks. PageRows.js adds the rows kept outside this list.
PAGES = {
    "global": ["Basics", "Alerts & sound", "Battery", "Input & apps", "Tools"],
    "desktop-shell": ["Theme", "Style", "Bar & dock", "Side panels", "Clock & light", "Popups & sound", "Screenshots"],
}
TABS = [t for tabs in PAGES.values() for t in tabs]
PAGE_OF = {t: page for page, tabs in PAGES.items() for t in tabs}
R = [{"page": PAGE_OF[r["tab"]], **r} for r in R]
# Rows keep their order inside a tab, except that the wallpaper comes first.
R.sort(key=lambda r: (TABS.index(r["tab"]), r["group"] != "WALLPAPER"))

out = ".pragma library\n\n"
out += "// The default desktop's settings (~/.config/toren/desktop/config.json),\n"
out += "// as the Hub shows them. `key` is the dotted path in that file, `def` the\n"
out += "// desktop's own default (modules/common/Config.qml), and `map`, where\n"
out += "// present, turns a shown choice into the value the file stores.\n"
out += "// `page` is the section the row is shown on.\n"
out += "// Generated from the desktop's Config.qml; regenerate when it changes.\n\n"
out += "var rows = " + json.dumps(R, indent=4, ensure_ascii=False) + ";\n"
sys.stdout.write(out)
