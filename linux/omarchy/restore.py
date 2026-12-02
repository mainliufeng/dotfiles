#!/usr/bin/env python3
"""Apply only version-qualified user deltas; never touch packaged defaults."""
import argparse
from collections import OrderedDict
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
EXTENSIONS = ("clipboard", "emojis", "image-picker")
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


def merge_hotkeys(old):
    edits = {"[Hotkey/TriggerKeys]": ["0=Control+space"], "[Hotkey/AltTriggerKeys]": []}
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


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    for option in ("--clash-profile", "--clash-state", "--clash-data"):
        parser.add_argument(option, type=Path)
    args = parser.parse_args()
    plan = OrderedDict()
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
            if dest.exists() and not dest.is_symlink() and dest.read_bytes() != content:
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
    fcitx = cfg / "fcitx5/config"
    raw = read_regular(fcitx).decode() if fcitx.exists() else ""
    plan[fcitx] = (merge_hotkeys(raw).encode(), 0o644)
    backup = state / f"before-{datetime.now().strftime('%Y%m%d-%H%M%S-%f')}"
    changed = 0
    for dest in plan:
        if dest.is_symlink() or any(p.is_symlink() for p in dest.parents if p != Path.home()):
            fail(f"Refusing to write through a symlink: {dest}")
    for dest, (content, mode) in plan.items():
        if dest.exists() and dest.read_bytes() == content and (mode != 0o755 or dest.stat().st_mode & 0o100):
            continue
        if not args.dry_run:
            if dest.exists():
                relative = dest.relative_to(cfg) if dest.is_relative_to(cfg) else Path("home") / dest.name
                atomic_write(backup / relative, dest.read_bytes(), 0o600)
            atomic_write(dest, content, mode)
        changed += 1
    print(f"Omarchy: {changed} {'planned' if args.dry_run else 'changed'} user files. Desktop not restarted.")
    if backup.is_dir():
        print(f"Omarchy: Backups of changed originals: {backup}")


if __name__ == "__main__":
    main()
