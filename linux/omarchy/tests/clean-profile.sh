#!/usr/bin/env bash
# Integration test on the already-installed Omarchy baseline. No sudo/desktop/traffic.
set -euo pipefail
umask 077
[[ $# == 2 ]] || { echo "usage: $0 KIT PRIVATE_PROFILE" >&2; exit 2; }
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.."
kit=$(realpath -- "$1")
profile=$(realpath -- "$2")
pacman -Q clash-verge-rev mihomo clash-geoip >/dev/null || { echo 'Require installed Clash packages to keep this a user-only test.' >&2; exit 1; }
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
export HOME=$scratch/home XDG_CONFIG_HOME=$scratch/cfg XDG_DATA_HOME=$scratch/data XDG_STATE_HOME=$scratch/state
mkdir -p "$HOME"
for path in hypr/hyprland.lua hypr/looknfeel.lua omarchy/shell.json fcitx5/config foot/foot.ini; do
  install -Dm644 "/usr/share/omarchy/config/$path" "$XDG_CONFIG_HOME/$path"
done
args=(--platform omarchy --bundle "$kit" --clash-profile "$profile")
./setup.sh "${args[@]}" --dry-run
[[ ! -e "$XDG_DATA_HOME" && ! -e "$XDG_STATE_HOME" && ! -e "$HOME/.zshrc" ]]
./setup.sh "${args[@]}"
python3 - <<'PY'
from pathlib import Path
import json, os
c=Path(os.environ['XDG_CONFIG_HOME'])
d=Path(os.environ['XDG_DATA_HOME'])/'io.github.clash-verge-rev.clash-verge-rev'
assert len(list((c/'omarchy/plugins').glob('*/manifest.json'))) == 15
imports = (c/'omarchy/plugins/liufeng.nav-menu/Menu.qml').read_text()
assert (c/'omarchy/plugins').as_uri() in imports and '@OMARCHY_PLUGIN_URL@' not in imports
ime = (c/'fcitx5/config').read_text()
assert '[Hotkey/TriggerKeys]\n0=Control+space\n' in ime
assert '[Hotkey/AltTriggerKeys]\n0=Shift_L\n' in ime
assert 'shell=/usr/bin/zsh' in (c/'foot/foot.ini').read_text()
assert 'zsh/omarchy.zsh' in (Path.home()/'.zshrc').read_text()
assert (c/'zsh/zoxide-history.zsh').is_file()
assert (c/'nvim/lua/plugins/liufeng-workflow.lua').is_file()
assert (c/'nvim/lua/plugins/liufeng-legacy-keys.lua').is_file()
assert all((c/'nvim/lua/liufeng'/name).is_file() for name in ('git-keys.lua', 'go-debug.lua', 'dap-ui.lua'))
look = (c/'hypr/looknfeel.lua').read_text()
assert look.count('chatgpt-skip-window-animation') == 1
assert 'border_size = 3' in look
shell = json.loads((c/'omarchy/shell.json').read_text())
assert shell['dock']['visibility'] == 'off'
assert all(k not in shell['dock'] for k in ('background', 'backdrop', 'autohide'))
assert 'omarchy.dock' not in shell.get('disabledPlugins', [])
assert 'omarchy.image-picker' not in shell.get('disabledPlugins', [])
assert not (c/'omarchy/plugins/liufeng.nav-image-picker').exists()
widgets = shell['bar']['layout']
assert sum(item['id']=='liufeng.nav-workspaces' for group in widgets.values() for item in group) == 1
assert sum(item['id']=='liufeng.layout' for group in widgets.values() for item in group) == 1
assert 'for (var slot = 1; slot <= root.slots; slot++)' in (c/'omarchy/plugins/liufeng.nav-workspaces/Workspaces.qml').read_text()
assert 'match = { class = "^chatgpt$" }' in look

assert (c/'hypr/hyprland.lua').read_text().count('require("hypr.v5")') == 1
assert (c/'hypr/hyprland.lua').read_text().count('require("hypr.fengdeck.loader")') == 1
assert all((c/'hypr/fengdeck'/name).is_file() for name in ('fengdeck.lua', 'geometry.lua', 'loader.lua'))
assert not (Path(os.environ['XDG_DATA_HOME'])/'applications/org.dotfiles.FengDeck.desktop').exists()

conf=json.loads((d/'profiles.yaml').read_text())
prof=next(x for x in conf['items'] if x['uid']==conf['current'])
assert (d/'profiles'/prof['file']).stat().st_mode & 0o077 == 0
assert all((d/n).stat().st_size for n in ('Country.mmdb','geoip.dat','geosite.dat'))
PY
./setup.sh "${args[@]}" | grep -F '0 changed user files'
