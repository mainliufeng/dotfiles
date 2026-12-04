#!/usr/bin/env bash
# Run on the version-qualified Omarchy host. Only temporary files are written;
# the portable entry uses a synthesized profile and never runs package installs.
set -euo pipefail
umask 077
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd -P)
kit=$(realpath -- "${1:-$HOME/Backups/omarchy-kit}")
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
backup="$scratch/portable"
bash "$repo/linux/omarchy/backup.sh" --prepare "$backup" "$kit"
(cd "$backup" && sha256sum --check --strict --status SHA256SUMS)
test ! -e "$backup/dotfiles/.git"

# Populate only the fixture's adjacent private bundle. No live profile read.
git init -q -b main "$scratch/fixture-source"
mkdir "$scratch/fixture-source/clash"
printf 'mixed-port: 7897\nproxies: []\n' > "$scratch/fixture-source/clash/config.yaml"
git -C "$scratch/fixture-source" add clash/config.yaml
git -C "$scratch/fixture-source" -c user.name=Fixture -c user.email=fixture@example.invalid \
  commit -q -m 'Synthetic local-only profile'
git -C "$scratch/fixture-source" bundle create "$backup/dotfiles-private.git.bundle" main

export HOME="$scratch/home" XDG_CONFIG_HOME="$scratch/cfg" XDG_DATA_HOME="$scratch/data" XDG_STATE_HOME="$scratch/state"
mkdir -p "$HOME"
for p in hypr/hyprland.lua hypr/looknfeel.lua omarchy/shell.json fcitx5/config foot/foot.ini; do
  install -Dm644 "/usr/share/omarchy/config/$p" "$XDG_CONFIG_HOME/$p"
done
# All Git transports but file are forbidden, and any accidental HTTP falls
# back to a closed loopback endpoint. The entry should use neither HTTP nor GitHub.
export GIT_ALLOW_PROTOCOL=file GIT_NO_LAZY_FETCH=1 GIT_TERMINAL_PROMPT=0
export http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9 HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 ALL_PROXY=http://127.0.0.1:9 NO_PROXY= no_proxy=
(cd "$backup" && bash dotfiles/setup.sh --platform omarchy --dry-run --install-cua --install-plasma) | tee "$scratch/portable.log"
grep -F 'Using the adjacent offline kit.' "$scratch/portable.log"
bash "$repo/setup.sh" --platform omarchy --bundle "$kit" \
  --clash-profile "$scratch/fixture-source/clash/config.yaml" --dry-run --install-cua --install-plasma | tee "$scratch/full.log"
cmp -s <(grep -E 'planned user files|enable local input|Plasma fallback:' "$scratch/portable.log") \
       <(grep -E 'planned user files|enable local input|Plasma fallback:' "$scratch/full.log")
test ! -e "$XDG_DATA_HOME" && test ! -e "$XDG_STATE_HOME" && test ! -e "$HOME/.zshrc"
# Dry-run skips CUA writes. Exercise the archived helper separately in a sandboxed home.
python3 "$backup/dotfiles/linux/omarchy/cua-setup.py" enable --config-dir "$XDG_CONFIG_HOME/hypr"
grep -F 'require("hypr.cua")' "$XDG_CONFIG_HOME/hypr/hyprland.lua"
cmp -s "$backup/dotfiles/linux/omarchy/cua.lua" "$XDG_CONFIG_HOME/hypr/cua.lua"
printf 'Portable and full-checkout preflight agree; archived CUA activation helper works.\n'
