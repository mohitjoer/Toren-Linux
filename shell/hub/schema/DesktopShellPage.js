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
        "tab": "Basics",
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
        "page": "global",
        "tab": "Alerts & sound",
        "group": "VOLUME",
        "key": "audio.protection.enable",
        "ctl": "sw",
        "label": "Limit volume jumps",
        "desc": "Stops the volume from jumping up suddenly",
        "def": false
    },
    {
        "page": "global",
        "tab": "Alerts & sound",
        "group": "NOTIFICATIONS",
        "key": "notifications.forceMonitor.enable",
        "ctl": "sw",
        "label": "One screen only",
        "desc": "Shows notifications on the screen named below",
        "def": false
    },
    {
        "page": "global",
        "tab": "Alerts & sound",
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
        "page": "global",
        "tab": "Alerts & sound",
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
        "page": "global",
        "tab": "Alerts & sound",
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
        "page": "global",
        "tab": "Battery",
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
        "page": "global",
        "tab": "Battery",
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
        "page": "global",
        "tab": "Battery",
        "group": "WARNINGS",
        "key": "sounds.battery",
        "ctl": "sw",
        "label": "Warning sound",
        "desc": "Plays a sound with the battery warnings",
        "def": false
    },
    {
        "page": "global",
        "tab": "Battery",
        "group": "SUSPEND",
        "key": "battery.automaticSuspend",
        "ctl": "sw",
        "label": "Suspend when empty",
        "desc": "Suspends the computer when the battery is nearly empty",
        "def": true
    },
    {
        "page": "global",
        "tab": "Battery",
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
        "page": "global",
        "tab": "Battery",
        "group": "WARNINGS",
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
        "page": "global",
        "tab": "Battery",
        "group": "SUSPEND",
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
        "page": "global",
        "tab": "Input & apps",
        "group": "INPUT",
        "key": "interactions.scrolling.fasterTouchpadScroll",
        "ctl": "sw",
        "label": "Faster touchpad scrolling",
        "desc": "Scrolls further per swipe in the desktop's panels",
        "def": false
    },
    {
        "page": "global",
        "tab": "Input & apps",
        "group": "APPS",
        "key": "apps.terminal",
        "ctl": "text",
        "label": "Terminal",
        "desc": "The terminal shortcuts and shell actions open",
        "def": "toren-app terminal",
        "eg": "kitty -1"
    },
    {
        "page": "global",
        "tab": "Input & apps",
        "group": "INPUT",
        "key": "osk.layout",
        "ctl": "text",
        "label": "On-screen keyboard layout",
        "desc": "The keyboard layout the on-screen keyboard starts with",
        "def": "qwerty_full",
        "eg": "qwerty_full"
    },
    {
        "page": "global",
        "tab": "Input & apps",
        "group": "INPUT",
        "key": "osk.pinnedOnStartup",
        "ctl": "sw",
        "label": "Pin the on-screen keyboard",
        "desc": "Shows the on-screen keyboard at login",
        "def": false
    },
    {
        "page": "global",
        "tab": "Input & apps",
        "group": "INPUT",
        "key": "interactions.scrolling.mouseScrollDeltaThreshold",
        "ctl": "step",
        "label": "Mouse scroll threshold",
        "desc": "The smallest wheel step treated as a mouse scroll",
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
        "page": "global",
        "tab": "Input & apps",
        "group": "INPUT",
        "key": "interactions.scrolling.mouseScrollFactor",
        "ctl": "step",
        "label": "Mouse scroll speed",
        "desc": "How far a mouse wheel step scrolls in the desktop's panels",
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
        "page": "global",
        "tab": "Input & apps",
        "group": "INPUT",
        "key": "interactions.scrolling.touchpadScrollFactor",
        "ctl": "step",
        "label": "Touchpad scroll speed",
        "desc": "How far a touchpad scroll moves in the desktop's panels",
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
        "page": "global",
        "tab": "Input & apps",
        "group": "INPUT",
        "key": "interactions.deadPixelWorkaround.enable",
        "ctl": "sw",
        "label": "Dead-pixel workaround",
        "desc": "Keeps a margin off the very edge of the screen for the corner gestures",
        "def": false
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SCREENSHOTS",
        "key": "screenSnip.savePath",
        "ctl": "text",
        "label": "Screenshot folder",
        "desc": "Where screenshots are saved. Empty: the Print key uses Pictures/Screenshots, and the bar's button only copies",
        "def": "",
        "eg": "~/Pictures/Screenshots"
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH",
        "key": "search.engineBaseUrl",
        "ctl": "text",
        "label": "Web search",
        "desc": "The address a web search opens; the query is added at the end",
        "def": "https://www.google.com/search?q=",
        "eg": "https://duckduckgo.com/?q="
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH",
        "key": "search.sloppy",
        "ctl": "sw",
        "label": "Forgiving search",
        "desc": "Finds apps even with typos (slower on many apps)",
        "def": false
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH PREFIXES",
        "key": "search.prefix.app",
        "ctl": "text",
        "label": "Apps",
        "desc": "Type this first to search only apps",
        "def": ">",
        "eg": ">"
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH PREFIXES",
        "key": "search.prefix.clipboard",
        "ctl": "text",
        "label": "Clipboard",
        "desc": "Type this first to search the clipboard",
        "def": ";",
        "eg": ";"
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH PREFIXES",
        "key": "search.prefix.emojis",
        "ctl": "text",
        "label": "Emoji",
        "desc": "Type this first to search emoji",
        "def": ":",
        "eg": ":"
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH PREFIXES",
        "key": "search.prefix.math",
        "ctl": "text",
        "label": "Calculator",
        "desc": "Type this first to calculate",
        "def": "=",
        "eg": "="
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH PREFIXES",
        "key": "search.prefix.shellCommand",
        "ctl": "text",
        "label": "Command",
        "desc": "Type this first to run a shell command",
        "def": "$",
        "eg": "$"
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH PREFIXES",
        "key": "search.prefix.webSearch",
        "ctl": "text",
        "label": "Web",
        "desc": "Type this first to search the web",
        "def": "?",
        "eg": "?"
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH",
        "key": "search.prefix.action",
        "ctl": "text",
        "label": "Actions",
        "desc": "Type this first to search desktop actions",
        "def": "/",
        "eg": "/"
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH",
        "key": "search.prefix.showDefaultActionsWithoutPrefix",
        "ctl": "sw",
        "label": "Actions without a prefix",
        "desc": "Lists desktop actions in plain search too",
        "def": true
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH",
        "key": "search.nonAppResultDelay",
        "ctl": "step",
        "label": "Result delay",
        "desc": "How long search waits before showing non-app results",
        "def": 30,
        "unit": "ms",
        "from": 0,
        "to": 500
    },
    {
        "page": "global",
        "tab": "Tools",
        "group": "SEARCH",
        "key": "search.excludedSites",
        "ctl": "multi",
        "label": "Excluded sites",
        "desc": "Sites web search never opens",
        "def": [
            "quora.com",
            "facebook.com"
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
        "group": "WALLPAPER COLOURS",
        "key": "appearance.wallpaperTheming.enableAppsAndShell",
        "ctl": "sw",
        "label": "Desktop and GTK apps",
        "desc": "Take their colours from the wallpaper",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Theme",
        "group": "WALLPAPER COLOURS",
        "key": "appearance.wallpaperTheming.enableQtApps",
        "ctl": "sw",
        "label": "Qt apps",
        "desc": "Take their colours from the wallpaper",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Theme",
        "group": "WALLPAPER COLOURS",
        "key": "appearance.wallpaperTheming.enableTerminal",
        "ctl": "sw",
        "label": "Terminal",
        "desc": "Takes its colours from the wallpaper",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "TRANSPARENCY",
        "key": "appearance.transparency.enable",
        "ctl": "sw",
        "label": "Transparency",
        "desc": "Lets the wallpaper show through panels and menus",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "SCREEN",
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
        "group": "CORNERS",
        "key": "toren.gtkRoundedCorners",
        "ctl": "sw",
        "label": "Rounded corners",
        "desc": "Windows, panels, menus and apps. Off makes them all square. Apps already open change when reopened",
        "store": "gtk-corners",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "BACKGROUND",
        "key": "background.parallax.enableWorkspace",
        "ctl": "sw",
        "label": "Parallax on workspaces",
        "desc": "The wallpaper slides a little as you change workspace",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "BACKGROUND",
        "key": "background.parallax.workspaceZoom",
        "ctl": "slid",
        "label": "Parallax zoom",
        "desc": "How much the wallpaper is enlarged to slide",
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
        "key": "overview.scale",
        "ctl": "slid",
        "label": "Overview size",
        "desc": "Each workspace's size in the overview, against the screen",
        "def": 0.18,
        "lo": 0.1,
        "hi": 0.4
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "OVERVIEW",
        "key": "overview.centerIcons",
        "ctl": "sw",
        "label": "Centred app icons",
        "desc": "Draws each window's app icon in its middle",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "TRANSPARENCY",
        "key": "appearance.transparency.automatic",
        "ctl": "sw",
        "label": "Automatic transparency",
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
        "group": "BACKGROUND",
        "key": "appearance.extraBackgroundTint",
        "ctl": "sw",
        "label": "Tinted layers",
        "desc": "Tints the desktop's background layers toward the accent colour",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "BACKGROUND",
        "key": "background.hideWhenFullscreen",
        "ctl": "sw",
        "label": "Hide widgets over fullscreen apps",
        "desc": "Hides the wallpaper widgets while a fullscreen app is up",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Style",
        "group": "TRANSPARENCY",
        "key": "appearance.transparency.backgroundTransparency",
        "ctl": "slid",
        "label": "Wallpaper transparency",
        "desc": "How see-through the wallpaper layer is",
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
        "label": "Panel transparency",
        "desc": "How see-through panels and menus are",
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
        "tab": "Bar & dock",
        "group": "POSITION",
        "key": "bar.bottom",
        "ctl": "sw",
        "label": "Bar at the bottom",
        "desc": "Moves the bar from the top edge to the bottom edge",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "POSITION",
        "key": "bar.autoHide.enable",
        "ctl": "sw",
        "label": "Hide the bar",
        "desc": "The bar slides away and comes back when the pointer reaches its edge",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "SHAPE",
        "key": "bar.cornerStyle",
        "ctl": "seg",
        "label": "Bar silhouette & corners",
        "desc": "Hug: the bar meets the screen corners. Float: a raised strip. Rect: a flat rectangle",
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
        "page": "desktop-shell",
        "tab": "Bar & dock",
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
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "DOCK",
        "key": "dock.enable",
        "ctl": "sw",
        "label": "Dock",
        "desc": "The app dock at the bottom of the screen",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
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
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "DOCK",
        "key": "dock.monochromeIcons",
        "ctl": "sw",
        "label": "Monochrome icons",
        "desc": "Tints the dock's icons to the colour scheme",
        "def": false,
        "when": {
            "dock.enable": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "SHAPE",
        "key": "bar.borderless",
        "ctl": "sw",
        "label": "Plain items",
        "desc": "Draws the bar's items without the boxes that group them",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "INDICATORS",
        "key": "bar.indicators.notifications.showUnreadCount",
        "ctl": "sw",
        "label": "Unread count",
        "desc": "Shows how many notifications are waiting",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "INDICATORS",
        "key": "bar.tooltips.clickToShow",
        "ctl": "sw",
        "label": "Tooltips on click",
        "desc": "Shows the bar's tooltips on click instead of on hover",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "TRAY",
        "key": "tray.monochromeIcons",
        "ctl": "sw",
        "label": "Monochrome tray icons",
        "desc": "Tints the tray's app icons to the colour scheme",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "USAGE",
        "key": "resources.updateInterval",
        "ctl": "step",
        "label": "Resource refresh",
        "desc": "How often CPU and memory are read for the bar",
        "def": 3000,
        "unit": "ms",
        "from": 1000,
        "to": 10000
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "POSITION",
        "key": "bar.vertical",
        "ctl": "sw",
        "label": "Vertical bar",
        "desc": "Stands the bar on the left edge, or the right with Bar at the bottom on",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "SHAPE",
        "key": "bar.showBackground",
        "ctl": "sw",
        "label": "Bar background",
        "desc": "Off leaves the bar's items floating on the wallpaper",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "POSITION",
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
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "POSITION",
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
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "TRAY",
        "key": "tray.filterPassive",
        "ctl": "sw",
        "label": "Hide idle tray icons",
        "desc": "Hides tray icons of apps that say they have nothing to show",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "POSITION",
        "key": "bar.autoHide.hoverRegionWidth",
        "ctl": "step",
        "label": "Reveal strip width",
        "desc": "How close the pointer must be to the edge to reveal the hidden bar",
        "def": 2,
        "unit": "px",
        "from": 1,
        "to": 10,
        "when": {
            "bar.autoHide.enable": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "POSITION",
        "key": "bar.autoHide.showWhenPressingSuper.delay",
        "ctl": "step",
        "label": "Super hold delay",
        "desc": "How long Super is held before the hidden bar appears",
        "def": 140,
        "unit": "ms",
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
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "USAGE",
        "key": "bar.resources.cpuWarningThreshold",
        "ctl": "step",
        "label": "CPU warning",
        "desc": "Warns in the resources popup above this load",
        "def": 90,
        "unit": "%",
        "from": 50,
        "to": 100
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "USAGE",
        "key": "bar.resources.memoryWarningThreshold",
        "ctl": "step",
        "label": "Memory warning",
        "desc": "Warns in the resources popup above this use",
        "def": 95,
        "unit": "%",
        "from": 50,
        "to": 100
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "USAGE",
        "key": "bar.resources.swapWarningThreshold",
        "ctl": "step",
        "label": "Swap warning",
        "desc": "Warns in the resources popup above this use",
        "def": 85,
        "unit": "%",
        "from": 50,
        "to": 100
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "TRAY",
        "key": "tray.showItemId",
        "ctl": "sw",
        "label": "Show tray item ids",
        "desc": "Adds each tray item's id to its tooltip",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "TRAY",
        "key": "tray.invertPinnedItems",
        "ctl": "sw",
        "label": "Invert pinned tray items",
        "desc": "Makes the pinned list a blocklist instead of a whitelist",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Bar & dock",
        "group": "USAGE",
        "key": "resources.historyLength",
        "ctl": "step",
        "label": "Graph history",
        "desc": "How many samples the resource graphs keep",
        "def": 60,
        "from": 10,
        "to": 600
    },
    {
        "page": "desktop-shell",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.enable",
        "ctl": "sw",
        "label": "Open from screen corners",
        "desc": "Clicking a top corner opens that side's sidebar. Turn on Rounded screen corners in Style first",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.clickless",
        "ctl": "sw",
        "label": "Open on hover",
        "desc": "Opens the sidebar when the pointer reaches the corner, without a click",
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
        "page": "desktop-shell",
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
        "page": "desktop-shell",
        "tab": "Side panels",
        "group": "QUICK SETTINGS",
        "key": "sidebar.quickSliders.enable",
        "ctl": "sw",
        "label": "Quick sliders",
        "desc": "Volume and brightness sliders in the right sidebar",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.bottom",
        "ctl": "sw",
        "label": "Bottom corners open sidebars too",
        "desc": "The bottom corners open the sidebars like the top ones",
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
        "page": "desktop-shell",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.cornerRegionWidth",
        "ctl": "step",
        "label": "Corner width",
        "desc": "How wide a screen corner's clickable area is",
        "def": 250,
        "unit": "px",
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
        "page": "desktop-shell",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.cornerRegionHeight",
        "ctl": "step",
        "label": "Corner height",
        "desc": "How tall a screen corner's clickable area is",
        "def": 5,
        "unit": "px",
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
        "page": "desktop-shell",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.visualize",
        "ctl": "sw",
        "label": "Show corner hints",
        "desc": "Marks the corners that open sidebars",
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
        "page": "desktop-shell",
        "tab": "Side panels",
        "group": "SCREEN CORNERS",
        "key": "sidebar.cornerOpen.clicklessCornerEnd",
        "ctl": "sw",
        "label": "Open at the very edge",
        "desc": "Pushing the pointer against the screen edge at a corner opens the sidebar",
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
        "page": "desktop-shell",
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
        "page": "desktop-shell",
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
        "page": "desktop-shell",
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
        "page": "desktop-shell",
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
        "page": "desktop-shell",
        "tab": "Clock & light",
        "group": "BAR CLOCK",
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
        "page": "desktop-shell",
        "tab": "Clock & light",
        "group": "BAR CLOCK",
        "key": "time.secondPrecision",
        "ctl": "sw",
        "label": "Seconds",
        "desc": "Shows seconds in the clock",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Clock & light",
        "group": "NIGHT LIGHT",
        "key": "light.night.automatic",
        "ctl": "sw",
        "label": "Night light on a schedule",
        "desc": "Warms the screen colours between the times below",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Clock & light",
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
        "page": "desktop-shell",
        "tab": "Clock & light",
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
        "page": "desktop-shell",
        "tab": "Clock & light",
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
        "page": "desktop-shell",
        "tab": "Clock & light",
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
        "tab": "Clock & light",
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
        "tab": "Clock & light",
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
        "tab": "Clock & light",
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
        "tab": "Clock & light",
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
        "tab": "Clock & light",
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
        "tab": "Clock & light",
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
        "tab": "Clock & light",
        "group": "BRIGHT SCREENS",
        "key": "light.antiFlashbang.enable",
        "ctl": "sw",
        "label": "Dim bright screens",
        "desc": "Darkens very bright windows a little so a white page does not dazzle at night",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Clock & light",
        "group": "BAR CLOCK",
        "key": "time.shortDateFormat",
        "ctl": "text",
        "label": "Short date",
        "desc": "The date on the vertical bar; dd is the day and MM the month",
        "def": "dd/MM",
        "eg": "dd/MM",
        "when": {
            "bar.vertical": [
                true
            ]
        }
    },
    {
        "page": "desktop-shell",
        "tab": "Popups & sound",
        "group": "POPUPS",
        "key": "notifications.timeout",
        "ctl": "step",
        "label": "Notification time",
        "desc": "How long a notification stays on screen",
        "def": 7000,
        "unit": "ms",
        "from": 1000,
        "to": 30000
    },
    {
        "page": "desktop-shell",
        "tab": "Popups & sound",
        "group": "POPUPS",
        "key": "osd.timeout",
        "ctl": "step",
        "label": "Volume and brightness popup",
        "desc": "How long the volume or brightness popup stays",
        "def": 1000,
        "unit": "ms",
        "from": 500,
        "to": 5000
    },
    {
        "page": "desktop-shell",
        "tab": "Popups & sound",
        "group": "SOUND",
        "key": "sounds.theme",
        "ctl": "text",
        "label": "Sound theme",
        "desc": "The freedesktop sound theme the desktop plays",
        "def": "freedesktop",
        "eg": "freedesktop"
    },
    {
        "page": "desktop-shell",
        "tab": "Screenshots",
        "group": "SELECTION",
        "key": "regionSelector.targetRegions.windows",
        "ctl": "sw",
        "label": "Snap to windows",
        "desc": "The region selector offers whole windows",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Screenshots",
        "group": "SELECTION",
        "key": "regionSelector.targetRegions.layers",
        "ctl": "sw",
        "label": "Snap to panels",
        "desc": "The region selector offers the bar and other panels",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Screenshots",
        "group": "SELECTION",
        "key": "regionSelector.rect.showAimLines",
        "ctl": "sw",
        "label": "Aim lines",
        "desc": "Guide lines across the screen while selecting",
        "def": true
    },
    {
        "page": "desktop-shell",
        "tab": "Screenshots",
        "group": "SELECTION",
        "key": "regionSelector.targetRegions.showLabel",
        "ctl": "sw",
        "label": "Label regions",
        "desc": "Names the region being selected",
        "def": false
    },
    {
        "page": "desktop-shell",
        "tab": "Screenshots",
        "group": "SELECTION",
        "key": "regionSelector.targetRegions.opacity",
        "ctl": "slid",
        "label": "Region shade",
        "desc": "How dark the area outside the selection is",
        "def": 0.3,
        "lo": 0,
        "hi": 1
    },
    {
        "page": "desktop-shell",
        "tab": "Screenshots",
        "group": "SELECTION",
        "key": "regionSelector.targetRegions.selectionPadding",
        "ctl": "step",
        "label": "Selection padding",
        "desc": "Gap kept around a whole-window selection",
        "def": 5,
        "unit": "px",
        "from": 0,
        "to": 20
    },
    {
        "page": "desktop-shell",
        "tab": "Screenshots",
        "group": "CIRCLE",
        "key": "regionSelector.circle.padding",
        "ctl": "step",
        "label": "Circle padding",
        "desc": "Gap around a circular selection",
        "def": 10,
        "unit": "px",
        "from": 0,
        "to": 40
    },
    {
        "page": "desktop-shell",
        "tab": "Screenshots",
        "group": "CIRCLE",
        "key": "regionSelector.circle.strokeWidth",
        "ctl": "step",
        "label": "Circle outline",
        "desc": "Thickness of a circular selection's outline",
        "def": 6,
        "unit": "px",
        "from": 1,
        "to": 20
    }
];
