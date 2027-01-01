.pragma library

// Global: the cross-cutting preferences that are not tied to one surface --
// interface language, regional formats (dates/numbers/currency), the machine
// location (weather + clock), and the shell text size. Every key is a plain
// shell.json value (src "shell"), so the daemon persists and the shell retunes
// live. These were collected here from Desktop (weather) and from nowhere at all
// (language, text size were config-only, with no editor), so each key lives in
// exactly one page -- no overlap.
//
// Under the default desktop, the language, regional-format and weather rows
// write shell.json keys that desktop never reads, so no page shows them. The
// ones that act there are placed by PageRows.js: the time zone on General, and
// the app fonts toren-shell applies on Appearance.

var rows = [
    {
        "tab": "",
        "group": "LANGUAGE & REGION",
        "key": "language",
        "label": "Language",
        "desc": "Interface language; Auto follows your system locale.",
        "ctl": "pick",
        "src": "shell",
        // the list is not written here: `set` points the picker at the one
        // language table (toren/i18n/langs.json, via I18n), so adding a
        // language never means editing this file.
        "set": "languages"
    }, {
        "tab": "",
        "group": "LANGUAGE & REGION",
        "key": "formatLocale",
        "label": "Regional formats",
        "desc": "Dates, numbers and month names use this region.",
        "ctl": "pick",
        "src": "shell",
        "set": "locales"
    }, {
        "tab": "",
        "group": "LOCATION",
        "key": "weatherLocation",
        "label": "Location",
        "desc": "Search a city, or type auto to read it from your IP. Empty shows no weather.",
        "ctl": "location",
        "src": "shell"
    }, {
        "tab": "Time & date",
        "group": "TIME ZONE",
        "key": "timezone",
        "label": "Time zone",
        "desc": "The system clock's time zone; applied live.",
        "ctl": "timezone"
    }, {
        "tab": "",
        "group": "LOCATION",
        "key": "weatherUnit",
        "label": "Temperature units",
        "desc": "Auto follows your locale.",
        "ctl": "seg",
        "src": "shell",
        "opts": ["auto", "celsius", "fahrenheit"]
    }, {
        "tab": "Fonts",
        "group": "FONT",
        "key": "fontFamily",
        "label": "System font",
        "desc": "One font for the desktop and apps. The terminal keeps its own.",
        "ctl": "pick",
        "src": "shell",
        "opts": []
    }, {
        "tab": "Fonts",
        "group": "FONT",
        "key": "fontSize",
        "label": "Font size",
        "desc": "Base text size in points for apps.",
        "ctl": "step",
        "src": "shell",
        "lo": 8,
        "hi": 24,
        "unit": " pt"
    }
];
