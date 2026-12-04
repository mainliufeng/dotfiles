#!/usr/bin/env python3
"""Restore the compatible subset of the saved Plasma 6 shortcuts."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

if subprocess.run(["pgrep", "-u", str(os.getuid()), "-x", "kwin_wayland"],
                  stdout=subprocess.DEVNULL, check=False).returncode == 0:
    print("Plasma is active; exit it and rerun plasma-personal.py to restore shortcuts.")
    raise SystemExit(0)

repo = Path(__file__).resolve().parents[2]
source = repo / "linux/desktop/kde/plasma6.kksrc"
cfg = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config"))
state = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
state /= "dotfiles/omarchy/plasma-before-restore"
cfg.mkdir(parents=True, exist_ok=True)

def read_sections(path):
    groups = {"": {}}
    current = groups[""]
    if path.exists():
        for line in path.read_text().splitlines():
            if line.startswith("[") and line.endswith("]"):
                current = groups.setdefault(line, {})
            elif "=" in line and not line.lstrip().startswith(("#", ";")):
                key, value = line.split("=", 1)
                current[key] = value
    return groups

old = read_sections(source)
shortcuts_file = cfg / "kglobalshortcutsrc"
current = read_sections(shortcuts_file)
actions = {
    "[kwin]": ["Window Close", "Window Maximize", "Window Minimize", "Walk Through Windows",
               *[f"Switch to Desktop {i}" for i in range(1, 10)],
               *[f"Window to Desktop {i}" for i in range(1, 10)]],
    "[ksmserver]": ["Lock Session"],
    "[org.kde.krunner.desktop]": ["_launch", "RunClipboard"],
    "[org.kde.dolphin.desktop]": ["_launch"],
    "[org.kde.konsole.desktop]": ["_launch"],
}
restored = {}
for group, keys in actions.items():
    saved = old[group[:-1] + "][Global Shortcuts]"]
    for key in keys:
        restored[group, key] = saved[key].split("; ")
taken = {key for keys in restored.values() for key in keys}
# Retain default/descriptor fields; remove only overlapping active bindings.
for group, items in current.items():
    if not group or group.count("[") != 1:
        continue
    for k, value in list(items.items()):
        active, sep, tail = value.partition(",")
        if not sep or (group, k) in restored:
            continue
        bindings = active.split(r"\t")
        if taken.intersection(bindings):
            left = [key for key in bindings if key not in taken]
            items[k] = (r"\t".join(left) or "none") + "," + tail
for (group, key), bindings in restored.items():
    items = current.setdefault(group, {})
    _, sep, tail = items.get(key, "").partition(",")
    items[key] = r"\t".join(bindings) + "," + (tail if sep else "none," + key)

def merge_file(path, groups):
    # Preserve unrelated lines, comments, and special KConfig sections.
    text = path.read_text() if path.exists() else ""
    output = []
    section = ""
    emitted = set()
    def finish():
        output.extend(f"{k}={v}" for k, v in groups.get(section, {}).items()
                      if (section, k) not in emitted)
        emitted.update((section, k) for k in groups.get(section, {}))
    for line in text.splitlines():
        if line.startswith("[") and line.endswith("]"):
            finish()
            section = line
        key = line.split("=", 1)[0]
        if "=" in line and key in groups.get(section, {}) and not line.lstrip().startswith(("#", ";")):
            line = f"{key}={groups[section][key]}"
            emitted.add((section, key))
        output.append(line)
    finish()
    for name, values in groups.items():
        if name and values and not any(line == name for line in output):
            output.extend(["", name, *(f"{k}={v}" for k, v in values.items())])
    updated = "\n".join(output) + "\n"
    if updated == text:
        return
    if path.is_symlink():
        raise SystemExit(f"Refusing to replace linked Plasma config: {path}")
    state.mkdir(parents=True, exist_ok=True)
    backup = state / path.name
    if path.exists() and not backup.exists():
        shutil.copy2(path, backup)
    with tempfile.NamedTemporaryFile(mode="w", dir=cfg, delete=False) as f:
        f.write(updated)
    os.replace(f.name, path)

kwin_file = cfg / "kwinrc"
kwin = read_sections(kwin_file)
desktop_count = kwin.get("[Desktops]", {}).get("Number", "1")
if desktop_count.isdecimal() and int(desktop_count) < 9:
    kwin.setdefault("[Desktops]", {})["Number"] = "9"
kwin.setdefault("[Plugins]", {})["zoomEnabled"] = "false"
kwin.setdefault("[Effect-zoom]", {})["InitialZoom"] = "1"
if Path("/usr/share/applications/org.fcitx.Fcitx5.desktop").is_file():
    kwin.setdefault("[Wayland]", {}).update(
        InputMethod="/usr/share/applications/org.fcitx.Fcitx5.desktop",
        VirtualKeyboardEnabled="true",
    )
merge_file(shortcuts_file, current)
merge_file(kwin_file, kwin)
print("Plasma personal shortcuts restored without restarting the desktop.")
