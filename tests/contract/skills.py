#!/usr/bin/env python3
"""The agent skills must describe the desktop that ships: every shortcut, settings
page and link they name exists, and no settings page is left out."""
import glob
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SKILLS = os.path.join(ROOT, "shell/agent/skills")


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


bad = []

binds = json.loads(read("session/binds.json"))["binds"]
chords = {c["chord"].lower() for b in binds for c in [b, *b.get("also", [])]}
for row in re.findall(r"^\| ((?:Super|Ctrl|Alt|Shift|Print).*?) \|", read("shell/agent/skills/toren/shortcuts.md"), re.M):
    bad += [f"shortcuts.md: {k} is not a shortcut" for k in row.split(", ") if k.lower() not in chords]

settings, tweaks = read("shell/agent/skills/toren/settings.md").split("## Toren Tweaks: pages")
hub = read("shell/hub/Hub.qml")
pages = set(re.findall(r'\{ key: "([\w-]+)", name: "([^"]+)"', hub[hub.index("var settingsGroups"):hub.index("var navGroups")]))
told = {(key, name) for name, key in re.findall(r"^\| \*\*(.+?)\*\* \|.*\| `([\w-]+)` \|$", settings, re.M)}
bad += [f"settings.md: Settings has no page {n} ({k})" for k, n in told - pages]
bad += [f"settings.md: the page {n} ({k}) is missing" for k, n in pages - told]
# a page of Tweaks, or a tab of its Appearance page
rows = "".join(read(p) for p in glob.glob(os.path.join(ROOT, "shell/hub/schema/*.js"))) + hub[hub.index("var tweaksGroups"):hub.index("var settingsGroups")]
bad += [f"settings.md: Toren Tweaks has no page {n}" for n in re.findall(r"^\| \*\*(.+?)\*\* \|", tweaks, re.M) if f'"{n}"' not in rows]

for page in glob.glob(f"{SKILLS}/toren*/*.md"):
    with open(page, encoding="utf-8") as f:
        for link in re.findall(r"\]\(([\w./-]+\.md)\)", f.read()):
            if not os.path.exists(os.path.join(os.path.dirname(page), link)):
                bad.append(f"{os.path.relpath(page, SKILLS)}: {link} does not exist")

print("\n".join(bad))
print(f"{len(bad)} wrong, {len(chords)} shortcuts and {len(pages)} pages known")
sys.exit(bool(bad))
