"""Install or remove the small CUA activation hook in a user's Hyprland config."""
import argparse
import os
from pathlib import Path
import tempfile

HOOK = b'-- dotfiles: local CUA input\nrequire("hypr.cua")\n'

def atomic(path, data):
    if path.exists() and path.read_bytes() == data:
        return
    fd, name = tempfile.mkstemp(dir=path.parent, prefix=".dotfiles-cua-")
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
            os.fchmod(stream.fileno(), path.stat().st_mode & 0o777 if path.exists() else 0o600)
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("enable", "disable"))
    parser.add_argument("--config-dir", type=Path, default=Path(os.environ.get(
        "XDG_CONFIG_HOME") or Path.home() / ".config") / "hypr")
    args = parser.parse_args()
    entry = args.config_dir / "hyprland.lua"
    if not entry.is_file():
        parser.error(f"Hyprland Lua entry not found: {entry}")
    plugin_config = args.config_dir / "cua.lua"
    source = Path(__file__).with_name("cua.lua").read_bytes()
    original = entry.read_bytes()
    if args.action == "enable":
        if plugin_config.exists() and plugin_config.read_bytes() != source:
            parser.error(f"refusing to overwrite unmanaged configuration: {plugin_config}")
        atomic(plugin_config, source)
        if HOOK not in original:
            atomic(entry.resolve(), original + (b"" if original.endswith(b"\n") else b"\n") + b"\n" + HOOK)
    else:
        atomic(entry.resolve(), original.replace(HOOK, b""))
        if plugin_config.is_file() and plugin_config.read_bytes() == source:
            plugin_config.unlink()

if __name__ == "__main__":
    main()
