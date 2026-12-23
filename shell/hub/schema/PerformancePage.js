.pragma library

// PerformancePage as data, for the search index: the same rows the page draws,
// grouped the way it groups them.

var rows = [
    {
        "tab": "",
        "group": "POWER",
        "key": "autoPowerSaverOnBattery",
        "ctl": "sw",
        "src": "performance.json",
        "label": "Auto power saver on battery",
        "desc": "Switches to Power Saver when you unplug"
    },
    {
        "tab": "",
        "group": "EFFECTS",
        "key": "lowPowerMode",
        "ctl": "sw",
        "src": "performance.json",
        "caps": "liveConfigEval",
        "label": "Low power mode",
        "desc": "Turns blur and shadows off until you turn this off again"
    }
];
