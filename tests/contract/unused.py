#!/usr/bin/env python3
"""Nothing ships that nothing uses: every singleton in shell/Services/qmldir is used by
some QML, and every program in shell/bin and shell/scripts is named by something that is
not documentation or a test. Remove what this names."""
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CODE = ("shell", "shell-desktop", "session", "system", "desktop", "apps", "installation", "packaging", "migrations")
# Unused when this check was added; only ever take names out of it.
KNOWN = set("""
    ShellState Music AudioBars Notifs Equalizer Tray Dock DockPreview MusicPreview BarProducts
    Devices Weather Updates Camera Keypresses Toggles VoiceBars Capture Clipboard Events Holidays
    Keyring KeyboardLayout OsdFeed Polkit Session SessionActions Stash Sysinfo BluetoothDiscovery
    BtLink ScreenTime StatsFeed
    cliphist-thumbs.sh localsend.sh stash-download.sh toren-cmd-game-mode toren-cmd-qr-scan
    toren-cmd-radio toren-cmd-songrec
""".split())
# a comment, or a quoted string on one line (a `template` stays: it can hold code)
NOT_CODE = re.compile(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|//[^\n]*|/\*.*?\*/', re.S)


def files(top):
    for folder, dirs, names in os.walk(os.path.join(ROOT, top)):
        dirs[:] = [d for d in dirs if d not in ("target", "node_modules", "i18n", "translations", "tests", "vendor", "__pycache__")]
        for name in names:
            if not name.endswith((".md", ".svg", ".png", ".jpg", ".webp", ".ttf")) and "_test." not in name and ".test." not in name:
                path = os.path.join(folder, name)
                if not os.path.islink(path):
                    with open(path, encoding="utf-8", errors="ignore") as f:
                        yield os.path.relpath(path, ROOT), f.read()


code = {path: text for top in CODE for path, text in files(top)}
unused = []

# A file sees these singletons when it imports qs.Services or lies beside them; the
# lower-case qs.services has some of the same names.
sees = {p: NOT_CODE.sub(" ", t) for p, t in code.items() if p.startswith("shell/") and p.endswith(".qml")
        and (p.startswith("shell/Services/") or re.search(r"^\s*import qs\.Services\b", t, re.M))}
singletons = re.findall(r"^singleton (\w+) (\S+)", code["shell/Services/qmldir"], re.M)
for name, own in singletons:
    if not any(re.search(rf"\b{name}\b", t) for p, t in sees.items() if p != f"shell/Services/{own}"):
        unused.append((name, f"shell/Services/{own}: no QML uses the singleton {name}"))

programs = [p for p in code if os.path.dirname(p) in ("shell/bin", "shell/scripts")]
for path in programs:
    name = os.path.basename(path)
    if not any(re.search(rf"(?<![\w-]){re.escape(name)}(?![\w-])", t) for p, t in code.items() if p != path):
        unused.append((name, f"{path}: nothing runs {name}"))

bad = [line for name, line in unused if name not in KNOWN]
bad += [f"unused.py: {name} is in KNOWN but is used or gone" for name in sorted(KNOWN) if name not in dict(unused)]
print("\n".join(bad))
print(f"{len(bad)} wrong, {len(singletons)} singletons and {len(programs)} programs known")
sys.exit(bool(bad))
