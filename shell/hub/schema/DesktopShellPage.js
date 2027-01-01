.pragma library

// The default desktop's settings (~/.config/toren/desktop/config.json),
// as the Hub shows them. `key` is the dotted path in that file, `def` the
// desktop's own default (modules/common/Config.qml), and `map`, where
// present, turns a shown choice into the value the file stores.
// `page` is the section the row is shown on.
// Generated from the desktop's Config.qml; regenerate when it changes.

var rows = [
    {
        "page": "global",
        "tab": "Time & date",
        "group": "CLOCK",
        "key": "time.format",
        "ctl": "seg",
        "label": "Time format",
        "desc": "How the bar and lock screen show the time",
        "def": "hh:mm",
        "opts": [
            "24-hour",
            "12-hour"
        ],
        "map": {
            "24-hour": "hh:mm",
            "12-hour": "h:mm ap"
        }
    },
    {
        "page": "global",
        "tab": "Time & date",
        "group": "CLOCK",
        "key": "time.secondPrecision",
        "ctl": "sw",
        "label": "Seconds",
        "desc": "Shows seconds in the bar's clock",
        "def": false
    },
    {
        "page": "global",
        "tab": "Time & date",
        "group": "CLOCK",
        "key": "time.shortDateFormat",
        "ctl": "text",
        "label": "Short date",
        "desc": "The date on the vertical bar; dd is the day and MM the month",
        "def": "dd/MM",
        "eg": "dd/MM",
        "when": {
            "toren.barPosition": [
                "Left",
                "Right"
            ]
        }
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "WHAT SEARCH DOES",
        "key": "search.engineBaseUrl",
        "ctl": "text",
        "label": "Web search",
        "desc": "The address a web search opens; the query is added at the end",
        "def": "https://www.google.com/search?q=",
        "eg": "https://duckduckgo.com/?q="
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "WHAT SEARCH DOES",
        "key": "search.sloppy",
        "ctl": "sw",
        "label": "Allow typos",
        "desc": "Finds apps even when the name is misspelt",
        "def": false
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "WHAT SEARCH DOES",
        "key": "search.prefix.showDefaultActionsWithoutPrefix",
        "ctl": "sw",
        "label": "Show desktop actions",
        "desc": "Lists actions such as the dark theme in every search",
        "def": true
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "WHAT SEARCH DOES",
        "key": "search.nonAppResultDelay",
        "ctl": "step",
        "label": "Wait before other results",
        "desc": "How long search waits before it shows more than apps",
        "def": 30,
        "unit": "ms",
        "adv": true,
        "from": 0,
        "to": 500
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "WHAT SEARCH DOES",
        "key": "search.excludedSites",
        "ctl": "words",
        "label": "Leave out sites",
        "desc": "Web searches skip these; put a comma between them",
        "def": [
            "quora.com",
            "facebook.com"
        ],
        "adv": true
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "SEARCH ONLY ONE THING",
        "key": "search.prefix.app",
        "ctl": "text",
        "label": "Apps",
        "desc": "Type this first to search only apps",
        "def": ">",
        "eg": ">"
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "SEARCH ONLY ONE THING",
        "key": "search.prefix.clipboard",
        "ctl": "text",
        "label": "Clipboard",
        "desc": "Type this first to search the clipboard",
        "def": ";",
        "eg": ";"
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "SEARCH ONLY ONE THING",
        "key": "search.prefix.emojis",
        "ctl": "text",
        "label": "Emoji",
        "desc": "Type this first to search emoji",
        "def": ":",
        "eg": ":"
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "SEARCH ONLY ONE THING",
        "key": "search.prefix.math",
        "ctl": "text",
        "label": "Calculator",
        "desc": "Type this first to calculate",
        "def": "=",
        "eg": "="
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "SEARCH ONLY ONE THING",
        "key": "search.prefix.webSearch",
        "ctl": "text",
        "label": "Web",
        "desc": "Type this first to search the web",
        "def": "?",
        "eg": "?"
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "SEARCH ONLY ONE THING",
        "key": "search.prefix.shellCommand",
        "ctl": "text",
        "label": "Command",
        "desc": "Type this first to run a shell command",
        "def": "$",
        "eg": "$",
        "adv": true
    },
    {
        "page": "global",
        "tab": "Search",
        "group": "SEARCH ONLY ONE THING",
        "key": "search.prefix.action",
        "ctl": "text",
        "label": "Actions",
        "desc": "Type this first to search desktop actions",
        "def": "/",
        "eg": "/",
        "adv": true
    },
    {
        "page": "global",
        "tab": "Screenshots",
        "group": "SAVING",
        "key": "screenSnip.savePath",
        "ctl": "text",
        "label": "Screenshot folder",
        "desc": "Where screenshots are saved. Empty: the Print key uses Pictures/Screenshots, and the bar's button only copies",
        "def": "",
        "eg": "~/Pictures/Screenshots"
    },
    {
        "page": "global",
        "tab": "Screenshots",
        "group": "SELECTING AN AREA",
        "key": "regionSelector.targetRegions.windows",
        "ctl": "sw",
        "label": "Snap to windows",
        "desc": "Point at a window to take all of it",
        "def": true
    },
    {
        "page": "global",
        "tab": "Screenshots",
        "group": "SELECTING AN AREA",
        "key": "regionSelector.targetRegions.layers",
        "ctl": "sw",
        "label": "Snap to panels",
        "desc": "Point at the bar or another panel to take all of it",
        "def": false
    },
    {
        "page": "global",
        "tab": "Screenshots",
        "group": "SELECTING AN AREA",
        "key": "regionSelector.rect.showAimLines",
        "ctl": "sw",
        "label": "Aim lines",
        "desc": "Guide lines across the screen while selecting",
        "def": true
    },
    {
        "page": "global",
        "tab": "Screenshots",
        "group": "SELECTING AN AREA",
        "key": "regionSelector.targetRegions.showLabel",
        "ctl": "sw",
        "label": "Name what is selected",
        "desc": "Shows the window's name while you select",
        "def": false,
        "adv": true
    },
    {
        "page": "global",
        "tab": "Screenshots",
        "group": "SELECTING AN AREA",
        "key": "regionSelector.targetRegions.opacity",
        "ctl": "slid",
        "label": "Shade around the selection",
        "desc": "How dark the area outside the selection is",
        "def": 0.3,
        "adv": true,
        "lo": 0,
        "hi": 1
    },
    {
        "page": "global",
        "tab": "Screenshots",
        "group": "SELECTING AN AREA",
        "key": "regionSelector.targetRegions.selectionPadding",
        "ctl": "step",
        "label": "Space around a window",
        "desc": "Kept around a window when you take all of it",
        "def": 5,
        "unit": "px",
        "adv": true,
        "from": 0,
        "to": 20
    },
    {
        "page": "global",
        "tab": "Screenshots",
        "group": "SELECTING AN AREA",
        "key": "regionSelector.circle.padding",
        "ctl": "step",
        "label": "Space around a circle",
        "desc": "Kept around what you circle",
        "def": 10,
        "unit": "px",
        "adv": true,
        "from": 0,
        "to": 40
    },
    {
        "page": "global",
        "tab": "Screenshots",
        "group": "SELECTING AN AREA",
        "key": "regionSelector.circle.strokeWidth",
        "ctl": "step",
        "label": "Circle line width",
        "desc": "How thick the line you draw is",
        "def": 6,
        "unit": "px",
        "adv": true,
        "from": 1,
        "to": 20
    },
    {
        "page": "desktop-shell",
        "tab": "Theme",
        "group": "WALLPAPER",
        "key": "toren.wallpaperPicker",
        "ctl": "action",
        "label": "Wallpaper",
        "desc": "Pick the wallpaper; the colours follow it",
        "store": "action",
        "actionLabel": "Choose",
        "run": [
            "toren-wallpaper",
            "wallpaper",
            "ui"
        ]
    },
    {
        "page": "desktop-shell",
        "tab": "Theme",
        "group": "COLOURS",
        "key": "appearance.palette.type",
        "ctl": "seg",
        "label": "Colour scheme",
        "desc": "How colours are taken from the wallpaper",
        "def": "auto",
        "opts": [
            "Auto",
            "Tonal",
            "Neutral",
            "Vibrant",
            "Expressive",
            "Monochrome"
        ],
        "map": {
            "Auto": "auto",
            "Tonal": "scheme-tonal-spot",
            "Neutral": "scheme-neutral",
            "Vibrant": "scheme-rainbow",
            "Expressive": "scheme-expressive",
            "Monochrome": "scheme-monochrome"
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Theme",
        "group": "COLOURS",
        "key": "appearance.wallpaperTheming.enableAppsAndShell",
        "ctl": "sw",
        "label": "Colour the desktop and its apps",
        "desc": "They take their colours from the wallpaper",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Theme",
        "group": "COLOURS",
        "key": "appearance.wallpaperTheming.enableQtApps",
        "ctl": "sw",
        "label": "Colour Qt apps",
        "desc": "They take their colours from the wallpaper",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Theme",
        "group": "COLOURS",
        "key": "appearance.wallpaperTheming.enableTerminal",
        "ctl": "sw",
        "label": "Colour the terminal",
        "desc": "It takes its colours from the wallpaper",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "CORNERS",
        "key": "toren.gtkRoundedCorners",
        "ctl": "sw",
        "label": "Rounded corners",
        "desc": "Windows, panels, menus and apps. Off makes them all square. Apps already open change when reopened",
        "store": "gtk-corners",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "CORNERS",
        "key": "appearance.fakeScreenRounding",
        "ctl": "seg",
        "label": "Rounded screen corners",
        "desc": "Draws rounded corners over the screen's edges",
        "def": 0,
        "opts": [
            "Off",
            "Always",
            "Not fullscreen"
        ],
        "map": {
            "Off": 0,
            "Always": 1,
            "Not fullscreen": 2
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "TRANSPARENCY",
        "key": "appearance.transparency.enable",
        "ctl": "sw",
        "label": "Transparency",
        "desc": "Lets the wallpaper show through panels and menus",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "TRANSPARENCY",
        "key": "appearance.transparency.automatic",
        "ctl": "sw",
        "label": "Choose it for me",
        "desc": "Picks how see-through panels are from the wallpaper's brightness",
        "def": true,
        "when": {
            "appearance.transparency.enable": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "TRANSPARENCY",
        "key": "appearance.transparency.backgroundTransparency",
        "ctl": "slid",
        "label": "Panels",
        "desc": "How see-through the bar, panels and menus are",
        "def": 0.11,
        "lo": 0,
        "hi": 1,
        "when": {
            "appearance.transparency.enable": [
                true
            ],
            "appearance.transparency.automatic": [
                false
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "TRANSPARENCY",
        "key": "appearance.transparency.contentTransparency",
        "ctl": "slid",
        "label": "Cards inside panels",
        "desc": "How see-through the cards and lists in them are",
        "def": 0.57,
        "lo": 0,
        "hi": 1,
        "when": {
            "appearance.transparency.enable": [
                true
            ],
            "appearance.transparency.automatic": [
                false
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "TRANSPARENCY",
        "key": "appearance.extraBackgroundTint",
        "ctl": "sw",
        "label": "Tint backgrounds",
        "desc": "Colours the desktop's backgrounds a little with the accent",
        "def": true,
        "adv": true
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "MOTION",
        "key": "background.parallax.enableWorkspace",
        "ctl": "sw",
        "label": "Wallpaper moves with workspaces",
        "desc": "It slides a little as you change workspace",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "MOTION",
        "key": "background.parallax.workspaceZoom",
        "ctl": "slid",
        "label": "How far it moves",
        "desc": "The wallpaper is enlarged this much to have room to slide",
        "def": 1.07,
        "lo": 1.0,
        "hi": 1.5,
        "when": {
            "background.parallax.enableWorkspace": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "OVERVIEW",
        "key": "overview.tileSize",
        "ctl": "slid",
        "label": "Overview size",
        "desc": "How large Super+Tab draws each workspace; they shrink to fit when there are many",
        "def": 0.42,
        "lo": 0.15,
        "hi": 0.6
    },
    {
        "page": "desktop-shell",
        "tab": "Desktop clock",
        "group": "DESKTOP CLOCK",
        "key": "widgets.clockEnabled",
        "ctl": "sw",
        "label": "Clock on the desktop",
        "desc": "Draws a clock on the wallpaper",
        "store": "widgets",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Desktop clock",
        "group": "DESKTOP CLOCK",
        "key": "widgets.clockAnchor",
        "ctl": "chips",
        "label": "Position",
        "desc": "Where the desktop clock sits",
        "store": "widgets",
        "opts": [
            "Top left",
            "Top",
            "Top right",
            "Left",
            "Centre",
            "Right",
            "Bottom left",
            "Bottom",
            "Bottom right"
        ],
        "map": {
            "Top left": "top-left",
            "Top": "top",
            "Top right": "top-right",
            "Left": "left",
            "Centre": "center",
            "Right": "right",
            "Bottom left": "bottom-left",
            "Bottom": "bottom",
            "Bottom right": "bottom-right"
        },
        "def": "top-left",
        "when": {
            "widgets.clockEnabled": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Desktop clock",
        "group": "DESKTOP CLOCK",
        "key": "widgets.clockScale",
        "ctl": "slid",
        "label": "Size",
        "desc": "Scales the desktop clock",
        "store": "widgets",
        "lo": 0.5,
        "hi": 2.0,
        "def": 1.0,
        "when": {
            "widgets.clockEnabled": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Desktop clock",
        "group": "DESKTOP CLOCK",
        "key": "widgets.clockAccent",
        "ctl": "seg",
        "label": "Colour",
        "desc": "Wallpaper follows the colour scheme; Mono stays grey",
        "store": "widgets",
        "opts": [
            "Wallpaper",
            "Toren",
            "Mono"
        ],
        "map": {
            "Wallpaper": "palette",
            "Toren": "brand",
            "Mono": "mono"
        },
        "def": "palette",
        "when": {
            "widgets.clockEnabled": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Desktop clock",
        "group": "DESKTOP CLOCK",
        "key": "widgets.dateShow",
        "ctl": "sw",
        "label": "Date",
        "desc": "Shows today's date under the time",
        "store": "widgets",
        "def": true,
        "when": {
            "widgets.clockEnabled": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Desktop clock",
        "group": "DESKTOP CLOCK",
        "key": "widgets.clock24h",
        "ctl": "sw",
        "label": "24-hour",
        "desc": "Shows 14:30 rather than 2:30",
        "store": "widgets",
        "def": true,
        "when": {
            "widgets.clockEnabled": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Desktop clock",
        "group": "DESKTOP CLOCK",
        "key": "widgets.clockSeconds",
        "ctl": "sw",
        "label": "Seconds",
        "desc": "Adds seconds to the desktop clock",
        "store": "widgets",
        "def": false,
        "when": {
            "widgets.clockEnabled": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Desktop clock",
        "group": "DESKTOP CLOCK",
        "key": "background.hideWhenFullscreen",
        "ctl": "sw",
        "label": "Hide under fullscreen apps",
        "desc": "The desktop's clock goes away while an app fills the screen",
        "def": true,
        "adv": true,
        "when": {
            "widgets.clockEnabled": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "POSITION & SIZE",
        "key": "toren.barPosition",
        "ctl": "pictures",
        "label": "Bar position",
        "desc": "Moves the whole bar. Pop-ups and windows follow it",
        "store": "bar-position",
        "opts": [
            "Left",
            "Top",
            "Right",
            "Bottom"
        ],
        "def": "Top"
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "POSITION & SIZE",
        "key": "toren.barDesign",
        "ctl": "pictures",
        "label": "Bar design",
        "desc": "How the bar groups its items and shows the workspaces",
        "store": "bar-design",
        "opts": [
            "Pills",
            "Dock",
            "Line",
            "Blocks"
        ],
        "def": "Pills"
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "POSITION & SIZE",
        "key": "bar.thickness",
        "ctl": "slid",
        "label": "Bar thickness",
        "desc": "",
        "def": 31,
        "unit": "px",
        "from": 28,
        "to": 60,
        "step": 1
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "SHAPE",
        "key": "bar.cornerStyle",
        "ctl": "seg",
        "label": "Bar shape",
        "desc": "Hug: joins the screen corners. Float: a raised strip. Rect: a flat rectangle",
        "def": 2,
        "opts": [
            "Hug",
            "Float",
            "Rect"
        ],
        "map": {
            "Hug": 0,
            "Float": 1,
            "Rect": 2
        }
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "SHAPE",
        "key": "bar.floatStyleShadow",
        "ctl": "sw",
        "label": "Shadow",
        "desc": "A shadow under the bar when its shape is Float",
        "def": true,
        "when": {
            "bar.cornerStyle": [
                "Float"
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "SHAPE",
        "key": "bar.frame",
        "ctl": "sw",
        "label": "Screen frame",
        "desc": "Carries the bar's colour around the whole screen",
        "def": false
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "SHAPE",
        "key": "bar.frameWidth",
        "ctl": "slid",
        "label": "Frame width",
        "desc": "",
        "def": 7,
        "unit": "px",
        "from": 2,
        "to": 16,
        "step": 1,
        "when": {
            "bar.frame": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "SHAPE",
        "key": "bar.showBackground",
        "ctl": "sw",
        "label": "Bar background",
        "desc": "Off leaves the bar's items on the wallpaper",
        "def": true
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "HIDING",
        "key": "bar.autoHide.enable",
        "ctl": "sw",
        "label": "Hide the bar",
        "desc": "It slides away and comes back when the pointer reaches its edge",
        "def": false
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "HIDING",
        "key": "bar.autoHide.pushWindows",
        "ctl": "sw",
        "label": "Make room for the hidden bar",
        "desc": "Windows move aside when the hidden bar comes back",
        "def": false,
        "when": {
            "bar.autoHide.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "HIDING",
        "key": "bar.autoHide.showWhenPressingSuper.enable",
        "ctl": "sw",
        "label": "Show while holding Super",
        "desc": "The hidden bar comes back while the Super key is held",
        "def": true,
        "when": {
            "bar.autoHide.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "HIDING",
        "key": "bar.autoHide.showWhenPressingSuper.delay",
        "ctl": "step",
        "label": "How long to hold Super",
        "desc": "How long Super is held before the hidden bar appears",
        "def": 140,
        "unit": "ms",
        "adv": true,
        "from": 0,
        "to": 1000,
        "when": {
            "bar.autoHide.enable": [
                true
            ],
            "bar.autoHide.showWhenPressingSuper.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Bar",
        "group": "HIDING",
        "key": "bar.autoHide.hoverRegionWidth",
        "ctl": "step",
        "label": "How close to the edge",
        "desc": "How near the pointer must be for the bar to come back",
        "def": 2,
        "unit": "px",
        "adv": true,
        "from": 1,
        "to": 10,
        "when": {
            "bar.autoHide.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "SHOW ON THE BAR",
        "key": "bar.sections.launcher",
        "ctl": "sw",
        "label": "Launcher button",
        "desc": "The logo at the start of the bar",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "SHOW ON THE BAR",
        "key": "bar.sections.workspaces",
        "ctl": "sw",
        "label": "Workspaces",
        "desc": "The workspaces that are open",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "SHOW ON THE BAR",
        "key": "bar.sections.apps",
        "ctl": "sw",
        "label": "Apps",
        "desc": "Pinned and running apps, for a desktop without the dock",
        "def": false
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "SHOW ON THE BAR",
        "key": "bar.sections.media",
        "ctl": "sw",
        "label": "Music",
        "desc": "What is playing",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "SHOW ON THE BAR",
        "key": "bar.sections.usage",
        "ctl": "sw",
        "label": "CPU and memory",
        "desc": "",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "SHOW ON THE BAR",
        "key": "bar.sections.tray",
        "ctl": "sw",
        "label": "Tray icons",
        "desc": "Icons of apps that run in the background",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "SHOW ON THE BAR",
        "key": "bar.sections.clock",
        "ctl": "sw",
        "label": "Clock",
        "desc": "",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "SHOW ON THE BAR",
        "key": "bar.sections.status",
        "ctl": "sw",
        "label": "Status icons",
        "desc": "Network, Bluetooth, sound and notifications",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "SHOW ON THE BAR",
        "key": "bar.sections.battery",
        "ctl": "sw",
        "label": "Battery",
        "desc": "",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "SHOW ON THE BAR",
        "key": "bar.sections.power",
        "ctl": "sw",
        "label": "Power button",
        "desc": "Shut down, restart, sleep or log out",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "DETAILS",
        "key": "bar.indicators.notifications.showUnreadCount",
        "ctl": "sw",
        "label": "Number of notifications",
        "desc": "Shows how many are waiting",
        "def": false
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "DETAILS",
        "key": "bar.tooltips.clickToShow",
        "ctl": "sw",
        "label": "Open pop-ups with a click",
        "desc": "Instead of when the pointer is over them",
        "def": false
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "TRAY ICONS",
        "key": "tray.monochromeIcons",
        "ctl": "sw",
        "label": "One-colour icons",
        "desc": "Tints app icons to match the colour scheme",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "TRAY ICONS",
        "key": "tray.filterPassive",
        "ctl": "sw",
        "label": "Hide idle icons",
        "desc": "Hides apps that say they have nothing to show",
        "def": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "TRAY ICONS",
        "key": "tray.invertPinnedItems",
        "ctl": "sw",
        "label": "Show every icon on the bar",
        "desc": "On: all but the ones you put in the menu. Off: only the ones you pin",
        "def": true,
        "adv": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "TRAY ICONS",
        "key": "tray.showItemId",
        "ctl": "sw",
        "label": "Show each icon's id",
        "desc": "Adds it to the tooltip",
        "def": false,
        "adv": true
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "CPU AND MEMORY",
        "key": "bar.resources.cpuWarningThreshold",
        "ctl": "step",
        "label": "CPU warning",
        "desc": "Turns red above this load",
        "def": 90,
        "unit": "%",
        "from": 50,
        "to": 100
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "CPU AND MEMORY",
        "key": "bar.resources.memoryWarningThreshold",
        "ctl": "step",
        "label": "Memory warning",
        "desc": "Turns red above this use",
        "def": 95,
        "unit": "%",
        "from": 50,
        "to": 100
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "CPU AND MEMORY",
        "key": "bar.resources.swapWarningThreshold",
        "ctl": "step",
        "label": "Swap warning",
        "desc": "Turns red above this use",
        "def": 85,
        "unit": "%",
        "adv": true,
        "from": 50,
        "to": 100
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "CPU AND MEMORY",
        "key": "resources.updateInterval",
        "ctl": "step",
        "label": "Update every",
        "desc": "A longer time uses less battery",
        "def": 3000,
        "unit": "ms",
        "adv": true,
        "from": 1000,
        "to": 10000
    },
    {
        "page": "panels",
        "tab": "On the bar",
        "group": "CPU AND MEMORY",
        "key": "resources.historyLength",
        "ctl": "step",
        "label": "Graph length",
        "desc": "How many readings the graphs keep",
        "def": 60,
        "adv": true,
        "from": 10,
        "to": 600
    },
    {
        "page": "panels",
        "tab": "Dock",
        "group": "DOCK",
        "key": "dock.enable",
        "ctl": "sw",
        "label": "Dock",
        "desc": "The app dock at the bottom of the screen",
        "def": true
    },
    {
        "page": "panels",
        "tab": "Dock",
        "group": "DOCK",
        "key": "dock.pinnedOnStartup",
        "ctl": "sw",
        "label": "Always show",
        "desc": "Keeps the dock on screen instead of hiding it while a window is focused",
        "def": false,
        "when": {
            "dock.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Dock",
        "group": "DOCK",
        "key": "dock.monochromeIcons",
        "ctl": "sw",
        "label": "One-colour icons",
        "desc": "Tints the dock's icons to match the colour scheme",
        "def": false,
        "when": {
            "dock.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "QUICK SETTINGS",
        "key": "sidebar.quickToggles.style",
        "ctl": "seg",
        "label": "Quick settings layout",
        "desc": "Tiles of different sizes, or a row of round buttons",
        "def": "android",
        "opts": [
            "Tiles",
            "Classic"
        ],
        "map": {
            "Tiles": "android",
            "Classic": "classic"
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "QUICK SETTINGS",
        "key": "sidebar.quickSliders.enable",
        "ctl": "sw",
        "label": "Quick sliders",
        "desc": "Volume and brightness sliders in the right sidebar",
        "def": true
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "QUICK SETTINGS",
        "key": "sidebar.quickSliders.showVolume",
        "ctl": "sw",
        "label": "Volume slider",
        "desc": "Shows the volume slider in quick settings",
        "def": true,
        "when": {
            "sidebar.quickSliders.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "QUICK SETTINGS",
        "key": "sidebar.quickSliders.showBrightness",
        "ctl": "sw",
        "label": "Brightness slider",
        "desc": "Shows the brightness slider in quick settings",
        "def": true,
        "when": {
            "sidebar.quickSliders.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "QUICK SETTINGS",
        "key": "sidebar.quickSliders.showMic",
        "ctl": "sw",
        "label": "Microphone slider",
        "desc": "Shows the microphone slider in quick settings",
        "def": false,
        "when": {
            "sidebar.quickSliders.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.enable",
        "ctl": "sw",
        "label": "Open from screen corners",
        "desc": "Clicking a top corner opens that side's panel. Needs Rounded screen corners, in Appearance, Style",
        "def": true
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.clickless",
        "ctl": "sw",
        "label": "Open on hover",
        "desc": "Opens the panel when the pointer reaches the corner, without a click",
        "def": false,
        "when": {
            "appearance.fakeScreenRounding": [
                "Always",
                "Not fullscreen"
            ],
            "sidebar.cornerOpen.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.bottom",
        "ctl": "sw",
        "label": "Bottom corners too",
        "desc": "They open the panels like the top ones",
        "def": false,
        "when": {
            "appearance.fakeScreenRounding": [
                "Always",
                "Not fullscreen"
            ],
            "sidebar.cornerOpen.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.valueScroll",
        "ctl": "sw",
        "label": "Scroll on corners",
        "desc": "Scrolling over a left corner changes brightness, over a right corner the volume",
        "def": true,
        "when": {
            "appearance.fakeScreenRounding": [
                "Always",
                "Not fullscreen"
            ],
            "sidebar.cornerOpen.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.clicklessCornerEnd",
        "ctl": "sw",
        "label": "Open at the very edge",
        "desc": "Pushing the pointer against the screen edge at a corner opens the sidebar",
        "def": true,
        "adv": true,
        "when": {
            "appearance.fakeScreenRounding": [
                "Always",
                "Not fullscreen"
            ],
            "sidebar.cornerOpen.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.cornerRegionWidth",
        "ctl": "step",
        "label": "Corner width",
        "desc": "How wide a screen corner's clickable area is",
        "def": 250,
        "unit": "px",
        "adv": true,
        "from": 50,
        "to": 500,
        "when": {
            "appearance.fakeScreenRounding": [
                "Always",
                "Not fullscreen"
            ],
            "sidebar.cornerOpen.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.cornerRegionHeight",
        "ctl": "step",
        "label": "Corner height",
        "desc": "How tall a screen corner's clickable area is",
        "def": 5,
        "unit": "px",
        "adv": true,
        "from": 1,
        "to": 20,
        "when": {
            "appearance.fakeScreenRounding": [
                "Always",
                "Not fullscreen"
            ],
            "sidebar.cornerOpen.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.visualize",
        "ctl": "sw",
        "label": "Show where the corners are",
        "desc": "Marks the areas that open panels",
        "def": false,
        "adv": true,
        "when": {
            "appearance.fakeScreenRounding": [
                "Always",
                "Not fullscreen"
            ],
            "sidebar.cornerOpen.enable": [
                true
            ]
        }
    },
    {
        "page": "panels",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "interactions.deadPixelWorkaround.enable",
        "ctl": "sw",
        "label": "Keep off the very edge",
        "desc": "Leaves a thin margin, for a screen whose last pixels do not react",
        "def": false,
        "adv": true
    },
    {
        "page": "sound",
        "tab": "Sound",
        "group": "VOLUME",
        "key": "audio.protection.enable",
        "ctl": "sw",
        "label": "Limit volume jumps",
        "desc": "Stops the volume from jumping up suddenly",
        "def": false
    },
    {
        "page": "sound",
        "tab": "Sound",
        "group": "VOLUME",
        "key": "audio.protection.maxAllowed",
        "ctl": "step",
        "label": "Highest volume",
        "desc": "The volume never goes above this",
        "def": 99,
        "unit": "%",
        "from": 10,
        "to": 150,
        "when": {
            "audio.protection.enable": [
                true
            ]
        }
    },
    {
        "page": "sound",
        "tab": "Sound",
        "group": "VOLUME",
        "key": "audio.protection.maxAllowedIncrease",
        "ctl": "step",
        "label": "Largest jump",
        "desc": "The most the volume can rise in one step",
        "def": 10,
        "unit": "%",
        "from": 1,
        "to": 50,
        "when": {
            "audio.protection.enable": [
                true
            ]
        }
    },
    {
        "page": "sound",
        "tab": "Sound",
        "group": "SOUNDS",
        "key": "sounds.theme",
        "ctl": "text",
        "label": "Sound theme",
        "desc": "The name of the sound set the desktop plays",
        "def": "freedesktop",
        "eg": "freedesktop"
    },
    {
        "page": "sound",
        "tab": "Notifications",
        "group": "NOTIFICATIONS",
        "key": "notifications.timeout",
        "ctl": "step",
        "label": "Stay on screen for",
        "desc": "How long a notification shows",
        "def": 7000,
        "unit": "ms",
        "from": 1000,
        "to": 30000
    },
    {
        "page": "sound",
        "tab": "Notifications",
        "group": "NOTIFICATIONS",
        "key": "notifications.forceMonitor.enable",
        "ctl": "sw",
        "label": "One screen only",
        "desc": "Shows notifications only on the screen named below",
        "def": false
    },
    {
        "page": "sound",
        "tab": "Notifications",
        "group": "NOTIFICATIONS",
        "key": "notifications.forceMonitor.name",
        "ctl": "text",
        "label": "Screen",
        "desc": "The screen's name, as Displays lists it",
        "def": "",
        "eg": "eDP-1",
        "when": {
            "notifications.forceMonitor.enable": [
                true
            ]
        }
    },
    {
        "page": "sound",
        "tab": "Notifications",
        "group": "VOLUME AND BRIGHTNESS",
        "key": "osd.timeout",
        "ctl": "step",
        "label": "Stay on screen for",
        "desc": "How long the volume or brightness popup shows",
        "def": 1000,
        "unit": "ms",
        "from": 500,
        "to": 5000
    },
    {
        "page": "battery",
        "tab": "",
        "group": "CHARGING",
        "key": "toren.chargeLimit",
        "ctl": "step",
        "label": "Charge limit",
        "desc": "Stops charging at this level to keep the battery healthy; kept across reboots. Asks for your password",
        "store": "charge-limit",
        "unit": "%",
        "from": 50,
        "to": 100,
        "def": 80
    },
    {
        "page": "battery",
        "tab": "",
        "group": "CHARGING",
        "key": "battery.full",
        "ctl": "step",
        "label": "Full battery notice",
        "desc": "Tells you when the battery reaches this level (101 = never)",
        "def": 101,
        "unit": "%",
        "from": 50,
        "to": 101
    },
    {
        "page": "battery",
        "tab": "",
        "group": "WARNINGS",
        "key": "battery.low",
        "ctl": "step",
        "label": "Low battery warning",
        "desc": "Warns when the battery falls to this level",
        "def": 20,
        "unit": "%",
        "from": 5,
        "to": 50
    },
    {
        "page": "battery",
        "tab": "",
        "group": "WARNINGS",
        "key": "battery.critical",
        "ctl": "step",
        "label": "Critical battery warning",
        "desc": "Warns again at this level",
        "def": 5,
        "unit": "%",
        "from": 1,
        "to": 20
    },
    {
        "page": "battery",
        "tab": "",
        "group": "WARNINGS",
        "key": "sounds.battery",
        "ctl": "sw",
        "label": "Warning sound",
        "desc": "Plays a sound with the battery warnings",
        "def": false
    },
    {
        "page": "battery",
        "tab": "",
        "group": "WHEN EMPTY",
        "key": "battery.automaticSuspend",
        "ctl": "sw",
        "label": "Suspend when nearly empty",
        "desc": "Before the battery runs out",
        "def": true
    },
    {
        "page": "battery",
        "tab": "",
        "group": "WHEN EMPTY",
        "key": "battery.suspend",
        "ctl": "step",
        "label": "Suspend at",
        "desc": "The level at which the computer suspends",
        "def": 3,
        "unit": "%",
        "from": 1,
        "to": 15,
        "when": {
            "battery.automaticSuspend": [
                true
            ]
        }
    },
    {
        "page": "displays",
        "tab": "",
        "group": "NIGHT LIGHT",
        "key": "light.night.automatic",
        "ctl": "sw",
        "label": "Night light on a schedule",
        "desc": "Warms the screen colours between the times below",
        "def": true
    },
    {
        "page": "displays",
        "tab": "",
        "group": "NIGHT LIGHT",
        "key": "light.night.from",
        "ctl": "text",
        "label": "From",
        "desc": "24-hour time",
        "def": "19:00",
        "eg": "19:00",
        "when": {
            "light.night.automatic": [
                true
            ]
        }
    },
    {
        "page": "displays",
        "tab": "",
        "group": "NIGHT LIGHT",
        "key": "light.night.to",
        "ctl": "text",
        "label": "To",
        "desc": "24-hour time",
        "def": "06:30",
        "eg": "06:30",
        "when": {
            "light.night.automatic": [
                true
            ]
        }
    },
    {
        "page": "displays",
        "tab": "",
        "group": "NIGHT LIGHT",
        "key": "light.night.colorTemperature",
        "ctl": "step",
        "label": "Warmth",
        "desc": "Lower is warmer",
        "def": 5000,
        "unit": "K",
        "from": 2500,
        "to": 6500
    },
    {
        "page": "displays",
        "tab": "",
        "group": "NIGHT LIGHT",
        "key": "light.antiFlashbang.enable",
        "ctl": "sw",
        "label": "Dim bright screens",
        "desc": "Darkens very bright windows a little so a white page does not dazzle at night",
        "def": false
    },
    {
        "page": "input",
        "tab": "",
        "group": "SCROLLING IN PANELS",
        "key": "interactions.scrolling.fasterTouchpadScroll",
        "ctl": "sw",
        "label": "Own scroll speed for panels",
        "desc": "Sets how fast the desktop's own panels scroll; apps keep the speeds above",
        "def": false
    },
    {
        "page": "input",
        "tab": "",
        "group": "SCROLLING IN PANELS",
        "key": "interactions.scrolling.touchpadScrollFactor",
        "ctl": "step",
        "label": "Touchpad",
        "desc": "How far a swipe scrolls in panels",
        "def": 450,
        "from": 1,
        "to": 1000,
        "when": {
            "interactions.scrolling.fasterTouchpadScroll": [
                true
            ]
        }
    },
    {
        "page": "input",
        "tab": "",
        "group": "SCROLLING IN PANELS",
        "key": "interactions.scrolling.mouseScrollFactor",
        "ctl": "step",
        "label": "Mouse wheel",
        "desc": "How far one wheel step scrolls in panels",
        "def": 120,
        "from": 1,
        "to": 500,
        "when": {
            "interactions.scrolling.fasterTouchpadScroll": [
                true
            ]
        }
    },
    {
        "page": "input",
        "tab": "",
        "group": "SCROLLING IN PANELS",
        "key": "interactions.scrolling.mouseScrollDeltaThreshold",
        "ctl": "step",
        "label": "Counts as a mouse wheel from",
        "desc": "The smallest step taken for a wheel rather than a touchpad",
        "def": 120,
        "from": 1,
        "to": 500,
        "when": {
            "interactions.scrolling.fasterTouchpadScroll": [
                true
            ]
        }
    },
    {
        "page": "input",
        "tab": "",
        "group": "ON-SCREEN KEYBOARD",
        "key": "osk.pinnedOnStartup",
        "ctl": "sw",
        "label": "Show it at login",
        "desc": "Shows the on-screen keyboard at login",
        "def": false
    },
    {
        "page": "input",
        "tab": "",
        "group": "ON-SCREEN KEYBOARD",
        "key": "osk.layout",
        "ctl": "text",
        "label": "Layout",
        "desc": "The layout it starts with",
        "def": "qwerty_full",
        "eg": "qwerty_full"
    },
    {
        "page": "default-apps",
        "tab": "",
        "group": "TERMINAL",
        "key": "apps.terminal",
        "ctl": "text",
        "label": "Terminal",
        "desc": "Runs the commands you start from search. The one Super + Return opens is in Shortcuts, Apps",
        "def": "toren-app terminal",
        "eg": "kitty -1"
    }
];
