#!/usr/bin/env python3
"""Apply only version-qualified user deltas; never touch packaged defaults."""
import argparse
from collections import OrderedDict
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from datetime import datetime

here = Path(__file__).resolve().parent
overlay = here / "overlay"
cfg = Path(os.getenv("XDG_CONFIG_HOME") or Path.home() / ".config")
state = Path(os.getenv("XDG_STATE_HOME") or Path.home() / ".local/state") / "dotfiles/omarchy"
data = Path(os.getenv("XDG_DATA_HOME") or Path.home() / ".local/share")
app = data / "io.github.clash-verge-rev.clash-verge-rev"

BLOCK = '''-- BEGIN dotfiles Omarchy V5
require("hypr.v5")

local vim_grid = [[omarchy-shell shell toggle liufeng.nav-launcher '{}' || omarchy-shell omarchy.dock apps]]
o.rebind("SUPER + R", "V5: Apps (Vim navigation)", vim_grid)
o.rebind("SUPER + ALT + SPACE", "Apps (Vim navigation)", vim_grid)
-- END dotfiles Omarchy V5
'''
CHATGPT_RULE = """
-- Maximize ChatGPT immediately when focusing it in the Master stack.
hl.window_rule({
  name = "chatgpt-skip-window-animation",
  match = { class = "^chatgpt$" },
  no_anim = true,
})
"""
REPLACEMENTS = ("menu", "clock", "elsewhen", "weather", "agents", "bluetooth", "network", "audio", "monitor", "power")
EXTENSIONS = ("clipboard", "emojis")
ASSETS = ("Country.mmdb", "geoip.dat", "geosite.dat")


def fail(msg):
    raise SystemExit(f"Omarchy: {msg}")


def read_regular(p):
    if not p.is_file() or p.is_symlink():
        fail(f"Expected a regular file: {p}")
    return p.read_bytes()


def append_hypr(old):
    if BLOCK in old:
        return old
    if re.search(r'require\(["\']hypr\.v5["\']\)|dotfiles Omarchy V5', old):
        if 'require("hypr.v5")' in old and "liufeng.nav-launcher" in old:
            return old  # Adopt the currently working unmarked configuration.
        fail("Conflicting Hyprland V5 block; preserve and review the existing configuration.")
    if 'require("default.hypr.omarchy")' not in old:
        fail("Unexpected Hyprland config; cannot safely insert the Omarchy overlay.")
    return old.rstrip() + "\n\n" + BLOCK


def merge_shell(old):
    s = json.loads(old)
    try:
        for items in s["bar"]["layout"].values():
            for item in items:
                if item["id"] in {f"omarchy.{name}" for name in REPLACEMENTS}:
                    item["id"] = "liufeng.nav-" + item["id"].split(".", 1)[1]
        extra = s.setdefault("plugins", [])
        disabled = s.setdefault("disabledPlugins", [])
        restore = s.setdefault("cloneSourceRestores", [])
        current_ids = {item["id"] for items in s["bar"]["layout"].values() for item in items}
        for name in (*EXTENSIONS, "launcher"):
            wanted = f"liufeng.nav-{name}"
            if wanted not in {item["id"] for item in extra}:
                extra.append({"id": wanted})
        for name in ("menu", *EXTENSIONS):
            original = f"omarchy.{name}"
            clone = f"liufeng.nav-{name}"
            if name == "menu" and clone not in current_ids:
                continue
            if original not in disabled:
                disabled.append(original)
            if clone not in restore:
                restore.append(clone)
    except (AttributeError, KeyError, TypeError) as error:
        fail(f"Unexpected shell.json format ({type(error).__name__}).")
    modified = json.dumps(s, ensure_ascii=False, indent=2) + "\n"
    return old if json.loads(modified) == json.loads(old) else modified



WORKSPACE_WIDGET = "liufeng.nav-workspaces"
LAYOUT_WIDGET = "liufeng.layout"
BORDER_BLOCK = """-- BEGIN dotfiles window border
hl.config({ general = { border_size = 3 } })
-- END dotfiles window border
"""


def stock_visual_shell(s):
    """Keep the stock dock and picker; hide the dock without styling it."""
    clones = {"liufeng.dock", "liufeng.nav-image-picker"}
    if "plugins" in s:
        s["plugins"] = [item for item in s["plugins"] if item["id"] not in clones]
    if "disabledPlugins" in s:
        s["disabledPlugins"] = [
            name for name in s["disabledPlugins"]
            if name not in ("omarchy.dock", "omarchy.image-picker")
        ]
    if "cloneSourceRestores" in s:
        s["cloneSourceRestores"] = [name for name in s["cloneSourceRestores"] if name not in clones]
    dock = s.setdefault("dock", {})
    for key in ("background", "backdrop", "autohide"):
        dock.pop(key, None)
    dock["visibility"] = "off"
    return s


def desktop_style_shell(old):
    s = stock_visual_shell(json.loads(old))
    found = False
    for items in s["bar"]["layout"].values():
        for item in items:
            if item["id"] in ("omarchy.workspaces", WORKSPACE_WIDGET):
                item["id"] = WORKSPACE_WIDGET
                found = True
    if not found:
        fail("No existing workspace widget found; kept the user's bar layout.")
    if not any(item["id"] == LAYOUT_WIDGET for items in s["bar"]["layout"].values() for item in items):
        for items in s["bar"]["layout"].values():
            slot = next((i for i, item in enumerate(items) if item["id"] == WORKSPACE_WIDGET), None)
            if slot is not None:
                items.insert(slot + 1, {"id": LAYOUT_WIDGET})
                break
    for key in ("disabledPlugins", "cloneSourceRestores"):
        value = "omarchy.workspaces" if key == "disabledPlugins" else WORKSPACE_WIDGET
        target = s.setdefault(key, [])
        if value not in target:
            target.append(value)
    return old if json.loads(old) == s else json.dumps(s, ensure_ascii=False, indent=2) + "\n"


def plan_desktop_style(plan):
    shell = cfg / "omarchy/shell.json"
    look = cfg / "hypr/looknfeel.lua"
    original = read_regular(look).decode()
    existing = plan.get(look, (None, 0))[0]
    current = existing.decode() if existing is not None else original
    if BORDER_BLOCK not in current:
        current = current.rstrip() + "\n\n" + BORDER_BLOCK
    existing = plan.get(shell, (None, 0))[0]
    old = existing.decode() if existing is not None else read_regular(shell).decode()
    for widget in (WORKSPACE_WIDGET, LAYOUT_WIDGET):
        for path in sorted((overlay / "omarchy/plugins" / widget).iterdir()):
            dest = cfg / path.relative_to(overlay)
            contents = read_regular(path)
            if dest.exists() and read_regular(dest) != contents and not fengdeck_previous(dest):
                fail(f"Different local widget file; preserved for manual review: {dest.name}")
            plan[dest] = (contents, 0o644)
    plan[look] = (current.encode(), look.stat().st_mode & 0o777)
    plan[shell] = (desktop_style_shell(old).encode(), shell.stat().st_mode & 0o777)


def merge_hotkeys(old):
    edits = {"[Hotkey/TriggerKeys]": ["0=Control+space"], "[Hotkey/AltTriggerKeys]": ["0=Shift_L"]}
    pattern = re.compile(r"(?m)^\[Hotkey/(?:Alt)?TriggerKeys\][ \t]*\n(?:(?!^[ \t]*\[)[^\n]*\n?)*")
    found = set()

    def replace(match):
        section = match[0].splitlines()[0].strip()
        found.add(section)
        return "\n".join([section, *edits[section], "", ""])

    text = pattern.sub(replace, old)
    for section in edits:
        if section not in found:
            text = text.rstrip() + "\n\n" + "\n".join([section, *edits[section]]) + "\n"
    return text


def plan_input_method(plan):
    fcitx = cfg / "fcitx5/config"
    raw = read_regular(fcitx).decode() if fcitx.exists() else ""
    mode = fcitx.stat().st_mode & 0o777 if fcitx.exists() else 0o644
    plan[fcitx] = (merge_hotkeys(raw).encode(), mode)


def plan_clash(args, plan):
    if not (args.clash_profile or args.clash_state):
        return
    if app.exists() or app.is_symlink():
        print("Omarchy: Existing Clash Verge data detected; left untouched.")
        return
    geo = {}
    if args.clash_data:
        for name in ASSETS:
            path = args.clash_data / name
            geo[name] = read_regular(path)
        if any(not value for value in geo.values()):
            fail("Empty Clash GeoIP/GeoSite data in the bundle.")
    if args.clash_profile:
        profile = read_regular(args.clash_profile)
        if not geo:
            fail("Seed requires bundled clash-data/Country.mmdb, geoip.dat and geosite.dat.")
        uid = "Lomarchy0001"
        profiles = {
            "current": uid,
            "items": [{"uid": uid, "type": "local", "name": "Omarchy offline",
                       "file": f"{uid}.yaml", "updated": 0, "option": {}}]
        }
        files = {"profiles.yaml": (json.dumps(profiles) + "\n").encode(),
                 "verge.yaml": b"verge_mixed_port: 7897\nenable_system_proxy: false\nenable_tun_mode: false\n",
                 f"profiles/{uid}.yaml": profile, **geo}
        if not args.dry_run:
            with tempfile.TemporaryDirectory(prefix="omarchy-mihomo-") as name:
                d = Path(name)
                for name, value in geo.items():
                    (d / name).write_bytes(value)
                check = subprocess.run(["mihomo", "-t", "-d", str(d), "-f", str(args.clash_profile.resolve())],
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30, check=False)
                if check.returncode:
                    fail("Mihomo rejected the private profile; contents not printed.")
    else:
        files = {}
        for name in ("profiles.yaml", "verge.yaml", "config.yaml", "dns_config.yaml", *ASSETS):
            path = args.clash_state / name
            if path.exists() or path.is_symlink():
                files[name] = read_regular(path)
        profiles_dir = args.clash_state / "profiles"
        if profiles_dir.is_symlink() or not profiles_dir.is_dir() or "profiles.yaml" not in files:
            fail("Clash snapshot requires profiles.yaml and a regular profiles directory.")
        for path in sorted(profiles_dir.iterdir()):
            if re.fullmatch(r"[\w-]+\.(?:ya?ml|js)", path.name):
                files[f"profiles/{path.name}"] = read_regular(path)
        files = {**geo, **files}
    for name, content in files.items():
        plan[app / name] = (content, 0o600)
    print("Omarchy: Local Clash profile selected for first launch (existing states are never overwritten).")


def atomic_write(p, payload, mode):
    p.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    fd, name = tempfile.mkstemp(dir=p.parent, prefix=f".{p.name}.")
    q = Path(name)
    try:
        with os.fdopen(fd, "wb") as output:
            output.write(payload)
        q.chmod(mode)
        os.replace(q, p)
    finally:
        q.unlink(missing_ok=True)



FENGDECK_HOOK = '\n-- BEGIN dotfiles FengDeck\nrequire("hypr.fengdeck.loader")\n-- END dotfiles FengDeck\n'


FENGDECK_PREVIOUS = {
    "fengdeck.lua": "579cdc78987590e776e5dd291d49b3fb73f744d09545dc15ab26bac5059592e4",
    "geometry.lua": "e210bc6296a0236e499a9b11614a9922189f164dec00be64f5d25e0a17b7db6b",
    "v5.lua": "f6f7df12a4a255d8c92f91559cd0489e583c288a019661ada4ccc21a6feae103",
    "org.dotfiles.FengDeck.desktop": "978b87b2bef678a9a823fbd10f025cb180afd6e86b8a3cbead685723ec8eafc8",
}


FENGDECK_PREVIOUS_V2 = {
    "fengdeck.lua": "b3c9670be66ead465f15f12763382a5ac0a6950c1cdfee4bdeaec17cd34093b4",
    "v5.lua": "a199711fa6548b10df45a18e97c063d4ee79866fcb64148a5d91eda612aa3c67",
}


FENGDECK_PREVIOUS_V3 = {
    "v5.lua": "3890acb66b8dd1ae8e8515bbf3116ef179abc42be421b770c22ad7ff705115e6",
    "Workspaces.qml": "04e6c36aa35d3363d8befc031bf384a753b928a8dbdc73a19d60e5b232c05c36",
}


def fengdeck_previous(dest):
    return (dest.is_file() and not dest.is_symlink()
            and hashlib.sha256(dest.read_bytes()).hexdigest() in
            {v.get(dest.name) for v in (FENGDECK_PREVIOUS, FENGDECK_PREVIOUS_V2, FENGDECK_PREVIOUS_V3)})


def plan_fengdeck(plan, entry=None):
    hypr = cfg / "hypr/hyprland.lua"
    installed = read_regular(hypr)
    base = (entry if entry is not None else installed).decode()
    if FENGDECK_HOOK not in base:
        if 'require("default.hypr.omarchy")' not in base or "hypr.fengdeck.loader" in base:
            fail("Unexpected FengDeck or Hyprland loader; kept the current config unchanged.")
        base = base.rstrip() + "\n" + FENGDECK_HOOK
    source = here / "fengdeck"
    for name in ("fengdeck.lua", "geometry.lua", "loader.lua", "v5.lua"):
        dest = cfg / "hypr" / ("v5.lua" if name == "v5.lua" else f"fengdeck/{name}")
        content = read_regular((overlay / "hypr" if name == "v5.lua" else source) / name)
        if dest.exists() and read_regular(dest) != content and not fengdeck_previous(dest):
            fail(f"Existing FengDeck file differs; preserved for manual review: {dest.name}")
        plan[dest] = (content, 0o644)
    launcher = data / "applications/org.dotfiles.FengDeck.desktop"
    if fengdeck_previous(launcher):
        plan[launcher] = (None, 0)
    # Put the entry last so the module is present when Hyprland notices the write.
    plan.pop(hypr, None)
    plan[hypr] = (base.encode(), hypr.stat().st_mode & 0o777)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--fengdeck-only", action="store_true")
    parser.add_argument("--desktop-style-only", action="store_true")
    parser.add_argument("--input-method-only", action="store_true")
    for option in ("--clash-profile", "--clash-state", "--clash-data"):
        parser.add_argument(option, type=Path)
    args = parser.parse_args()
    plan = OrderedDict()
    if args.input_method_only:
        plan_input_method(plan)
        apply_plan(plan, args.dry_run)
        return
    if args.fengdeck_only:
        plan_fengdeck(plan)
        apply_plan(plan, args.dry_run)
        return
    if args.desktop_style_only:
        plan_fengdeck(plan)
        plan_desktop_style(plan)
        apply_plan(plan, args.dry_run)
        return
    plan_clash(args, plan)

    hypr, shell = cfg / "hypr/hyprland.lua", cfg / "omarchy/shell.json"
    if not hypr.is_file() or not shell.is_file():
        fail("Omarchy has not initialized the user's stock Hyprland and shell configuration.")
    config_edits = {hypr: (append_hypr(read_regular(hypr).decode()).encode(), 0o644),
                    shell: (merge_shell(read_regular(shell).decode()).encode(), 0o644)}
    for path in sorted(overlay.rglob("*")):
        if path.is_file():
            dest = cfg / path.relative_to(overlay)
            content = read_regular(path)
            if path.suffix == ".qml":
                url = (cfg / "omarchy/plugins").resolve().as_uri().encode()
                content = content.replace(b"@OMARCHY_PLUGIN_URL@", url)
            if (dest.exists() and not dest.is_symlink() and dest.read_bytes() != content
                    and not (dest in (cfg / "hypr/v5.lua",
                                       cfg / "omarchy/plugins" / WORKSPACE_WIDGET / "Workspaces.qml")
                             and fengdeck_previous(dest))):
                fail(f"Different local overlay exists; preserved for manual review: {dest.relative_to(cfg)}")
            plan[dest] = (content, 0o755 if "hooks" in path.parts else 0o644)
    foot = cfg / "foot/foot.ini"
    if foot.is_file() and not foot.is_symlink():
        foot_text = read_regular(foot).decode()
        if re.search(r"^\[main\][ \t]*$", foot_text, re.M):
            if not re.search(r"^[ \t]*shell[ \t]*=", foot_text, re.M):
                foot_text = re.sub(r"^(\[main\][ \t]*)$", r"\1\nshell=/usr/bin/zsh", foot_text, count=1, flags=re.M)
                config_edits[foot] = (foot_text.encode(), 0o644)
    looknfeel = cfg / "hypr/looknfeel.lua"
    if looknfeel.is_file() and not looknfeel.is_symlink():
        current = read_regular(looknfeel).decode()
        if "chatgpt-skip-window-animation" not in current:
            config_edits[looknfeel] = ((current.rstrip() + "\n" + CHATGPT_RULE).encode(), 0o644)
    plan.update(config_edits)
    zshrc = Path.home() / ".zshrc"
    if not zshrc.exists() and not zshrc.is_symlink():
        # Do not replace a pre-existing config (including an old dotfiles link).
        plan[zshrc] = (b'[[ ! -r "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/omarchy.zsh" ]] || source "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/omarchy.zsh"\n', 0o600)
    plan_input_method(plan)
    plan_fengdeck(plan, config_edits[hypr][0])
    plan_desktop_style(plan)
    apply_plan(plan, args.dry_run)


def apply_plan(plan, dry_run):
    backup = state / f"before-{datetime.now().strftime('%Y%m%d-%H%M%S-%f')}"
    changed = 0
    for dest in plan:
        if dest.is_symlink() or any(p.is_symlink() for p in dest.parents if p != Path.home()):
            fail(f"Refusing to write through a symlink: {dest}")
    for dest, (content, mode) in plan.items():
        if dest.exists() and dest.read_bytes() == content and (mode != 0o755 or dest.stat().st_mode & 0o100):
            continue
        if not dry_run:
            if dest.exists():
                relative = (dest.relative_to(cfg) if dest.is_relative_to(cfg) else
                            Path("data") / dest.relative_to(data) if dest.is_relative_to(data)
                            else Path("home") / dest.name)
                atomic_write(backup / relative, dest.read_bytes(), 0o600)
            if content is None:
                dest.unlink()
            else:
                atomic_write(dest, content, mode)
        changed += 1
    print(f"Omarchy: {changed} {'planned' if dry_run else 'changed'} user files. Desktop not restarted.")
    if backup.is_dir():
        print(f"Omarchy: Backups of changed originals: {backup}")


if __name__ == "__main__":
    main()
