.pragma library

// GpuPage as data. Generated from the page it replaces.
// Descriptions are written by hand; the inventory carries engineering
// notes, which are not user copy.

var rows = [
    {
        "tab": "",
        "group": "TOREN RENDERS ON",
        "key": "AQ_DRM_DEVICES",
        "label": "Graphics mode",
        "desc": "Which GPU renders the desktop; next login",
        "ctl": "seg",
        "src": "gpu.lua (override path via $ASURA_GPU_CONF; base honours $XDG_CONFIG_HOME)",
        "opts": [
            "hybrid",
            "performance"
        ]
    },
    {
        "tab": "",
        "group": "TUNING · THIS SESSION",
        "key": "",
        "label": "Power limit / TDP",
        "desc": "GPU power budget in watts, live for this session.",
        "ctl": "slid",
        "src": "toren-hubd gpu tune (runtime, resets on reboot)"
    },
    {
        "tab": "",
        "group": "TUNING · THIS SESSION",
        "key": "",
        "label": "Performance level",
        "desc": "AMD performance level: auto, low, or high.",
        "ctl": "seg",
        "src": "toren-hubd gpu tune (runtime, resets on reboot)"
    },
    {
        "tab": "",
        "group": "TUNING · THIS SESSION",
        "key": "",
        "label": "Persistence mode",
        "desc": "Keeps the NVIDIA driver loaded",
        "ctl": "sw",
        "src": "toren-hubd gpu tune (runtime, resets on reboot)"
    },
    {
        "tab": "",
        "group": "TUNING · THIS SESSION",
        "key": "",
        "label": "Overclock, undervolt and fan control",
        "desc": "GPU clock and fan control; resets on reboot",
        "ctl": "slid",
        "src": "toren-hubd gpu tune (runtime, resets on reboot)"
    },
    {
        "tab": "",
        "group": "TUNING · THIS SESSION",
        "key": "",
        "label": "Tuning presets",
        "desc": "Save and apply named tuning bundles.",
        "ctl": "action",
        "src": "~/.config/toren/gpu-presets.json"
    }
];
