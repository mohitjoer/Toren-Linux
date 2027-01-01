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
PLACE = ()
def group(page, tab, name):
    """Start a card: `page` is the section's key in Hub.qml."""
    global PLACE
    PLACE = (page, tab, name)
def row(key, ctl, label, desc, **kw):
    page, tab, group = PLACE
    if "store" in kw:
        # kept outside the desktop's config.json; the page reads and writes it
        r = {"page": page, "tab": tab, "group": group, "key": key, "ctl": ctl, "label": label, "desc": desc}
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
    r = {"page": page, "tab": tab, "group": group, "key": key, "ctl": ctl, "label": label, "desc": desc, "def": dv}
    r.update(kw); R.append(r)

# The settings, as Settings shows them: group() opens a card on a page and a tab,
# and the rows after it are on that card, in this order. A setting is in one
# place only. adv=True keeps a rarely needed one behind the card's "Show more".
# A Config.qml key that nothing in shell-desktop reads gets no row.
# General
group("global", "Time & date", "CLOCK")
row("time.format", "seg", "Time format", "How the bar and lock screen show the time", opts=["24-hour", "12-hour"], map={"24-hour": "hh:mm", "12-hour": "h:mm ap"})
row("time.secondPrecision", "sw", "Seconds", "Shows seconds in the bar's clock")
row("time.shortDateFormat", "text", "Short date", "The date on the vertical bar; dd is the day and MM the month", eg="dd/MM")
group("global", "Search", "WHAT SEARCH DOES")
row("search.engineBaseUrl", "text", "Web search", "The address a web search opens; the query is added at the end", eg="https://duckduckgo.com/?q=")
row("search.sloppy", "sw", "Allow typos", "Finds apps even when the name is misspelt")
row("search.prefix.showDefaultActionsWithoutPrefix", "sw", "Show desktop actions", "Lists actions such as the dark theme in every search")
row("search.nonAppResultDelay", "step", "Wait before other results", "How long search waits before it shows more than apps", unit="ms", adv=True, **{"from": 0, "to": 500})
row("search.excludedSites", "words", "Leave out sites", "Web searches skip these; put a comma between them", adv=True)
group("global", "Search", "SEARCH ONLY ONE THING")
row("search.prefix.app", "text", "Apps", "Type this first to search only apps", eg=">")
row("search.prefix.clipboard", "text", "Clipboard", "Type this first to search the clipboard", eg=";")
row("search.prefix.emojis", "text", "Emoji", "Type this first to search emoji", eg=":")
row("search.prefix.math", "text", "Calculator", "Type this first to calculate", eg="=")
row("search.prefix.webSearch", "text", "Web", "Type this first to search the web", eg="?")
row("search.prefix.shellCommand", "text", "Command", "Type this first to run a shell command", eg="$", adv=True)
row("search.prefix.action", "text", "Actions", "Type this first to search desktop actions", eg="/", adv=True)
group("global", "Screenshots", "SAVING")
row("screenSnip.savePath", "text", "Screenshot folder", "Where screenshots are saved. Empty: the Print key uses Pictures/Screenshots, and the bar's button only copies", eg="~/Pictures/Screenshots")
group("global", "Screenshots", "SELECTING AN AREA")
row("regionSelector.targetRegions.windows", "sw", "Snap to windows", "Point at a window to take all of it")
row("regionSelector.targetRegions.layers", "sw", "Snap to panels", "Point at the bar or another panel to take all of it")
row("regionSelector.rect.showAimLines", "sw", "Aim lines", "Guide lines across the screen while selecting")
row("regionSelector.targetRegions.showLabel", "sw", "Name what is selected", "Shows the window's name while you select", adv=True)
row("regionSelector.targetRegions.opacity", "slid", "Shade around the selection", "How dark the area outside the selection is", adv=True, **{"lo": 0, "hi": 1})
row("regionSelector.targetRegions.selectionPadding", "step", "Space around a window", "Kept around a window when you take all of it", unit="px", adv=True, **{"from": 0, "to": 20})
row("regionSelector.circle.padding", "step", "Space around a circle", "Kept around what you circle", unit="px", adv=True, **{"from": 0, "to": 40})
row("regionSelector.circle.strokeWidth", "step", "Circle line width", "How thick the line you draw is", unit="px", adv=True, **{"from": 1, "to": 20})

# Appearance
group("desktop-shell", "Theme", "WALLPAPER")
row("toren.wallpaperPicker", "action", "Wallpaper", "Pick the wallpaper; the colours follow it", store="action", actionLabel="Choose", run=["toren-wallpaper", "wallpaper", "ui"])
group("desktop-shell", "Theme", "COLOURS")
row("appearance.palette.type", "seg", "Colour scheme", "How colours are taken from the wallpaper", opts=["Auto", "Tonal", "Neutral", "Vibrant", "Expressive", "Monochrome"], map={"Auto": "auto", "Tonal": "scheme-tonal-spot", "Neutral": "scheme-neutral", "Vibrant": "scheme-rainbow",
         "Expressive": "scheme-expressive", "Monochrome": "scheme-monochrome"})
row("appearance.wallpaperTheming.enableAppsAndShell", "sw", "Colour the desktop and its apps", "They take their colours from the wallpaper")
row("appearance.wallpaperTheming.enableQtApps", "sw", "Colour Qt apps", "They take their colours from the wallpaper")
row("appearance.wallpaperTheming.enableTerminal", "sw", "Colour the terminal", "It takes its colours from the wallpaper")
group("desktop-shell", "Style", "CORNERS")
row("toren.gtkRoundedCorners", "sw", "Rounded corners", "Windows, panels, menus and apps. Off makes them all square. Apps already open change when reopened", store="gtk-corners", **{"def": True})
row("appearance.fakeScreenRounding", "seg", "Rounded screen corners", "Draws rounded corners over the screen's edges", opts=["Off", "Always", "Not fullscreen"], map={"Off": 0, "Always": 1, "Not fullscreen": 2})
group("desktop-shell", "Style", "TRANSPARENCY")
row("appearance.transparency.enable", "sw", "Transparency", "Lets the wallpaper show through panels and menus")
row("appearance.transparency.automatic", "sw", "Choose it for me", "Picks how see-through panels are from the wallpaper's brightness")
row("appearance.transparency.backgroundTransparency", "slid", "Panels", "How see-through the bar, panels and menus are", **{"lo": 0, "hi": 1})
row("appearance.transparency.contentTransparency", "slid", "Cards inside panels", "How see-through the cards and lists in them are", **{"lo": 0, "hi": 1})
row("appearance.extraBackgroundTint", "sw", "Tint backgrounds", "Colours the desktop's backgrounds a little with the accent", adv=True)
group("desktop-shell", "Style", "MOTION")
row("background.parallax.enableWorkspace", "sw", "Wallpaper moves with workspaces", "It slides a little as you change workspace")
row("background.parallax.workspaceZoom", "slid", "How far it moves", "The wallpaper is enlarged this much to have room to slide", **{"lo": 1.0, "hi": 1.5})
group("desktop-shell", "Style", "OVERVIEW")
row("overview.tileSize", "slid", "Overview size", "How large Super+Tab draws each workspace; they shrink to fit when there are many", **{"lo": 0.15, "hi": 0.6})
group("desktop-shell", "Desktop clock", "DESKTOP CLOCK")
row("widgets.clockEnabled", "sw", "Clock on the desktop", "Draws a clock on the wallpaper", store="widgets", **{"def": True})
row("widgets.clockAnchor", "chips", "Position", "Where the desktop clock sits", store="widgets", opts=['Top left', 'Top', 'Top right', 'Left', 'Centre', 'Right', 'Bottom left', 'Bottom', 'Bottom right'], map={'Top left': 'top-left', 'Top': 'top', 'Top right': 'top-right', 'Left': 'left', 'Centre': 'center', 'Right': 'right', 'Bottom left': 'bottom-left', 'Bottom': 'bottom', 'Bottom right': 'bottom-right'}, **{"def": "top-left"})
row("widgets.clockScale", "slid", "Size", "Scales the desktop clock", store="widgets", **{"lo": 0.5, "hi": 2.0, "def": 1.0})
row("widgets.clockAccent", "seg", "Colour", "Wallpaper follows the colour scheme; Mono stays grey", store="widgets", opts=["Wallpaper", "Toren", "Mono"], map={"Wallpaper": "palette", "Toren": "brand", "Mono": "mono"}, **{"def": "palette"})
row("widgets.dateShow", "sw", "Date", "Shows today's date under the time", store="widgets", **{"def": True})
row("widgets.clock24h", "sw", "24-hour", "Shows 14:30 rather than 2:30", store="widgets", **{"def": True})
row("widgets.clockSeconds", "sw", "Seconds", "Adds seconds to the desktop clock", store="widgets", **{"def": False})
row("background.hideWhenFullscreen", "sw", "Hide under fullscreen apps", "The desktop's clock goes away while an app fills the screen", adv=True)

# Bar & panels
group("panels", "Bar", "POSITION & SIZE")
row("toren.barPosition", "pictures", "Bar position", "Moves the whole bar. Pop-ups and windows follow it", store="bar-position", opts=["Left", "Top", "Right", "Bottom"], **{"def": "Top"})
row("toren.barDesign", "pictures", "Bar design", "How the bar groups its items and shows the workspaces", store="bar-design", opts=["Pills", "Dock", "Line", "Blocks"], **{"def": "Pills"})
row("bar.thickness", "slid", "Bar thickness", "", unit="px", **{"from": 28, "to": 60, "step": 1})
group("panels", "Bar", "SHAPE")
row("bar.cornerStyle", "seg", "Bar shape", "Hug: joins the screen corners. Float: a raised strip. Rect: a flat rectangle", opts=["Hug", "Float", "Rect"], map={"Hug": 0, "Float": 1, "Rect": 2})
row("bar.floatStyleShadow", "sw", "Shadow", "A shadow under the bar when its shape is Float")
row("bar.frame", "sw", "Screen frame", "Carries the bar's colour around the whole screen")
row("bar.frameWidth", "slid", "Frame width", "", unit="px", **{"from": 2, "to": 16, "step": 1})
row("bar.showBackground", "sw", "Bar background", "Off leaves the bar's items on the wallpaper")
group("panels", "Bar", "HIDING")
row("bar.autoHide.enable", "sw", "Hide the bar", "It slides away and comes back when the pointer reaches its edge")
row("bar.autoHide.pushWindows", "sw", "Make room for the hidden bar", "Windows move aside when the hidden bar comes back")
row("bar.autoHide.showWhenPressingSuper.enable", "sw", "Show while holding Super", "The hidden bar comes back while the Super key is held")
row("bar.autoHide.showWhenPressingSuper.delay", "step", "How long to hold Super", "How long Super is held before the hidden bar appears", unit="ms", adv=True, **{"from": 0, "to": 1000})
row("bar.autoHide.hoverRegionWidth", "step", "How close to the edge", "How near the pointer must be for the bar to come back", unit="px", adv=True, **{"from": 1, "to": 10})
group("panels", "On the bar", "SHOW ON THE BAR")
row("bar.sections.launcher", "sw", "Launcher button", "The logo at the start of the bar")
row("bar.sections.workspaces", "sw", "Workspaces", "The workspaces that are open")
row("bar.sections.apps", "sw", "Apps", "Pinned and running apps, for a desktop without the dock")
row("bar.sections.media", "sw", "Music", "What is playing")
row("bar.sections.usage", "sw", "CPU and memory", "")
row("bar.sections.tray", "sw", "Tray icons", "Icons of apps that run in the background")
row("bar.sections.clock", "sw", "Clock", "")
row("bar.sections.status", "sw", "Status icons", "Network, Bluetooth, sound and notifications")
row("bar.sections.battery", "sw", "Battery", "")
row("bar.sections.power", "sw", "Power button", "Shut down, restart, sleep or log out")
group("panels", "On the bar", "DETAILS")
row("bar.indicators.notifications.showUnreadCount", "sw", "Number of notifications", "Shows how many are waiting")
row("bar.tooltips.clickToShow", "sw", "Open pop-ups with a click", "Instead of when the pointer is over them")
group("panels", "On the bar", "TRAY ICONS")
row("tray.monochromeIcons", "sw", "One-colour icons", "Tints app icons to match the colour scheme")
row("tray.filterPassive", "sw", "Hide idle icons", "Hides apps that say they have nothing to show")
row("tray.invertPinnedItems", "sw", "Show every icon on the bar", "On: all but the ones you put in the menu. Off: only the ones you pin", adv=True)
row("tray.showItemId", "sw", "Show each icon's id", "Adds it to the tooltip", adv=True)
group("panels", "On the bar", "CPU AND MEMORY")
row("bar.resources.cpuWarningThreshold", "step", "CPU warning", "Turns red above this load", unit="%", **{"from": 50, "to": 100})
row("bar.resources.memoryWarningThreshold", "step", "Memory warning", "Turns red above this use", unit="%", **{"from": 50, "to": 100})
row("bar.resources.swapWarningThreshold", "step", "Swap warning", "Turns red above this use", unit="%", adv=True, **{"from": 50, "to": 100})
row("resources.updateInterval", "step", "Update every", "A longer time uses less battery", unit="ms", adv=True, **{"from": 1000, "to": 10000})
row("resources.historyLength", "step", "Graph length", "How many readings the graphs keep", adv=True, **{"from": 10, "to": 600})
group("panels", "Dock", "DOCK")
row("dock.enable", "sw", "Dock", "The app dock at the bottom of the screen")
row("dock.pinnedOnStartup", "sw", "Always show", "Keeps the dock on screen instead of hiding it while a window is focused")
row("dock.monochromeIcons", "sw", "One-colour icons", "Tints the dock's icons to match the colour scheme")
group("panels", "Side panels", "QUICK SETTINGS")
row("sidebar.quickToggles.style", "seg", "Quick settings layout", "Tiles of different sizes, or a row of round buttons", opts=["Tiles", "Classic"], map={"Tiles": "android", "Classic": "classic"})
row("sidebar.quickSliders.enable", "sw", "Quick sliders", "Volume and brightness sliders in the right sidebar")
row("sidebar.quickSliders.showVolume", "sw", "Volume slider", "Shows the volume slider in quick settings")
row("sidebar.quickSliders.showBrightness", "sw", "Brightness slider", "Shows the brightness slider in quick settings")
row("sidebar.quickSliders.showMic", "sw", "Microphone slider", "Shows the microphone slider in quick settings")
group("panels", "Side panels", "SCREEN CORNERS")
row("sidebar.cornerOpen.enable", "sw", "Open from screen corners", "Clicking a top corner opens that side's panel. Needs Rounded screen corners, in Appearance, Style")
row("sidebar.cornerOpen.clickless", "sw", "Open on hover", "Opens the panel when the pointer reaches the corner, without a click")
row("sidebar.cornerOpen.bottom", "sw", "Bottom corners too", "They open the panels like the top ones")
row("sidebar.cornerOpen.valueScroll", "sw", "Scroll on corners", "Scrolling over a left corner changes brightness, over a right corner the volume")
row("sidebar.cornerOpen.clicklessCornerEnd", "sw", "Open at the very edge", "Pushing the pointer against the screen edge at a corner opens the sidebar", adv=True)
row("sidebar.cornerOpen.cornerRegionWidth", "step", "Corner width", "How wide a screen corner's clickable area is", unit="px", adv=True, **{"from": 50, "to": 500})
row("sidebar.cornerOpen.cornerRegionHeight", "step", "Corner height", "How tall a screen corner's clickable area is", unit="px", adv=True, **{"from": 1, "to": 20})
row("sidebar.cornerOpen.visualize", "sw", "Show where the corners are", "Marks the areas that open panels", adv=True)
row("interactions.deadPixelWorkaround.enable", "sw", "Keep off the very edge", "Leaves a thin margin, for a screen whose last pixels do not react", adv=True)

# Sound & notifications
group("sound", "Sound", "VOLUME")
row("audio.protection.enable", "sw", "Limit volume jumps", "Stops the volume from jumping up suddenly")
row("audio.protection.maxAllowed", "step", "Highest volume", "The volume never goes above this", unit="%", **{"from": 10, "to": 150})
row("audio.protection.maxAllowedIncrease", "step", "Largest jump", "The most the volume can rise in one step", unit="%", **{"from": 1, "to": 50})
group("sound", "Sound", "SOUNDS")
row("sounds.theme", "text", "Sound theme", "The name of the sound set the desktop plays", eg="freedesktop")
group("sound", "Notifications", "NOTIFICATIONS")
row("notifications.timeout", "step", "Stay on screen for", "How long a notification shows", unit="ms", **{"from": 1000, "to": 30000})
row("notifications.forceMonitor.enable", "sw", "One screen only", "Shows notifications only on the screen named below")
row("notifications.forceMonitor.name", "text", "Screen", "The screen's name, as Displays lists it", eg="eDP-1")
group("sound", "Notifications", "VOLUME AND BRIGHTNESS")
row("osd.timeout", "step", "Stay on screen for", "How long the volume or brightness popup shows", unit="ms", **{"from": 500, "to": 5000})

# Battery
group("battery", "", "CHARGING")
row("toren.chargeLimit", "step", "Charge limit", "Stops charging at this level to keep the battery healthy; kept across reboots. Asks for your password", store="charge-limit", unit="%", **{"from": 50, "to": 100, "def": 80})
row("battery.full", "step", "Full battery notice", "Tells you when the battery reaches this level (101 = never)", unit="%", **{"from": 50, "to": 101})
group("battery", "", "WARNINGS")
row("battery.low", "step", "Low battery warning", "Warns when the battery falls to this level", unit="%", **{"from": 5, "to": 50})
row("battery.critical", "step", "Critical battery warning", "Warns again at this level", unit="%", **{"from": 1, "to": 20})
row("sounds.battery", "sw", "Warning sound", "Plays a sound with the battery warnings")
group("battery", "", "WHEN EMPTY")
row("battery.automaticSuspend", "sw", "Suspend when nearly empty", "Before the battery runs out")
row("battery.suspend", "step", "Suspend at", "The level at which the computer suspends", unit="%", **{"from": 1, "to": 15})

# Displays, Keyboard & mouse and Default apps draw these beside their own
group("displays", "", "NIGHT LIGHT")
row("light.night.automatic", "sw", "Night light on a schedule", "Warms the screen colours between the times below")
row("light.night.from", "text", "From", "24-hour time", eg="19:00")
row("light.night.to", "text", "To", "24-hour time", eg="06:30")
row("light.night.colorTemperature", "step", "Warmth", "Lower is warmer", unit="K", **{"from": 2500, "to": 6500})
row("light.antiFlashbang.enable", "sw", "Dim bright screens", "Darkens very bright windows a little so a white page does not dazzle at night")
group("input", "", "SCROLLING IN PANELS")
row("interactions.scrolling.fasterTouchpadScroll", "sw", "Own scroll speed for panels", "Sets how fast the desktop's own panels scroll; apps keep the speeds above")
row("interactions.scrolling.touchpadScrollFactor", "step", "Touchpad", "How far a swipe scrolls in panels", **{"from": 1, "to": 1000})
row("interactions.scrolling.mouseScrollFactor", "step", "Mouse wheel", "How far one wheel step scrolls in panels", **{"from": 1, "to": 500})
row("interactions.scrolling.mouseScrollDeltaThreshold", "step", "Counts as a mouse wheel from", "The smallest step taken for a wheel rather than a touchpad", **{"from": 1, "to": 500})
group("input", "", "ON-SCREEN KEYBOARD")
row("osk.pinnedOnStartup", "sw", "Show it at login", "Shows the on-screen keyboard at login")
row("osk.layout", "text", "Layout", "The layout it starts with", eg="qwerty_full")
group("default-apps", "", "TERMINAL")
row("apps.terminal", "text", "Terminal", "Runs the commands you start from search. The one Super + Return opens is in Shortcuts, Apps", eg="kitty -1")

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
    "background.hideWhenFullscreen": {"widgets.clockEnabled": [True]},
    "appearance.transparency.automatic": {"appearance.transparency.enable": [True]},
    "appearance.transparency.backgroundTransparency": {"appearance.transparency.enable": [True], "appearance.transparency.automatic": [False]},
    "appearance.transparency.contentTransparency": {"appearance.transparency.enable": [True], "appearance.transparency.automatic": [False]},
    "background.parallax.workspaceZoom": {"background.parallax.enableWorkspace": [True]},
    "light.night.from": {"light.night.automatic": [True]},
    "light.night.to": {"light.night.automatic": [True]},
    "bar.frameWidth": {"bar.frame": [True]},
    "time.shortDateFormat": {"toren.barPosition": ["Left", "Right"]},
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

out = ".pragma library\n\n"
out += "// The default desktop's settings (~/.config/toren/desktop/config.json),\n"
out += "// as the Hub shows them. `key` is the dotted path in that file, `def` the\n"
out += "// desktop's own default (modules/common/Config.qml), and `map`, where\n"
out += "// present, turns a shown choice into the value the file stores.\n"
out += "// `page` is the section the row is shown on.\n"
out += "// Generated from the desktop's Config.qml; regenerate when it changes.\n\n"
out += "var rows = " + json.dumps(R, indent=4, ensure_ascii=False) + ";\n"
sys.stdout.write(out)
