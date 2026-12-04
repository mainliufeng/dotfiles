#!/usr/bin/env bash
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
conf="$here/sddm-desktop-choice.conf"
target=/etc/sddm.conf.d/zz-local-desktop-choice.conf
die() { printf 'Plasma fallback: %s\n' "$*" >&2; exit 1; }
check_effective() {
  # --example-config prints compiled defaults, not merged local settings.
  python3 - "$conf" "$target" <<'PYCONF'
import configparser, glob, sys
src, target = sys.argv[1:]
parser = configparser.RawConfigParser(strict=False)
parser.optionxform = str
paths = sorted(glob.glob("/usr/lib/sddm/sddm.conf.d/*.conf"))
paths += sorted(set(glob.glob("/etc/sddm.conf.d/*.conf") + [target]))
paths += ["/etc/sddm.conf"]
parser.read([src if p == target else p for p in paths])
for section, name, expected in (("Theme", "Current", "breeze"),
    ("Autologin", "User", ""), ("Autologin", "Session", ""),
    ("Autologin", "Relogin", "false")):
    if parser.get(section, name, fallback=None) != expected:
        sys.exit(1)
PYCONF
}
[[ -d /etc/sddm.conf.d && -x /usr/bin/sddm-greeter-qt6 ]] || die 'Expected an installed Qt6 SDDM.'
[[ ! -L $target ]] || die "Refusing to follow $target."
if [[ -e $target ]]; then
  [[ -f $target ]] || die "Existing $target is not a regular file."
  cmp -s -- "$conf" "$target" || cmp -s -- <(sed 's/^Current=breeze$/Current=/' "$conf") "$target" ||
    die "Existing $target differs; left it unchanged."
fi
packages=(plasma-desktop konsole dolphin)
missing=()
for pkg in "${packages[@]}"; do
  pacman -Q -- "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
done
pkg_sudo=(sudo)
[[ -z ${https_proxy:-} ]] || pkg_sudo+=(--preserve-env=http_proxy,https_proxy,HTTP_PROXY,HTTPS_PROXY)
if (("${#missing[@]}")); then
  names=$(pacman -Sp --needed --print-format '%n' -- "${missing[@]}") || die 'Cannot resolve packages from current repositories.'
  [[ -n $names ]] || die 'Pacman returned an empty install plan.'
  while IFS= read -r name; do
    [[ -z $name ]] || ! pacman -Q -- "$name" >/dev/null 2>&1 ||
      die "Would replace installed $name; review the upgrade separately."
  done <<< "$names"
  "${pkg_sudo[@]}" pacman -S --needed -- "${missing[@]}"
fi
pacman -Q -- "${packages[@]}" >/dev/null || die 'Plasma packages were not installed.'
[[ -x /usr/bin/startplasma-wayland && -s /usr/share/wayland-sessions/plasma.desktop ]] ||
  die 'Missing Plasma Wayland session.'
[[ -s /usr/local/share/wayland-sessions/omarchy.desktop || -s /usr/share/wayland-sessions/omarchy.desktop ]] ||
  die 'Missing Omarchy session; no login change made.'
grep -qx 'QtVersion=6' /usr/share/sddm/themes/breeze/metadata.desktop ||
  die 'Missing Breeze Qt6 theme.'
check_effective || die 'Other SDDM settings would override the session picker; no login change made.'
python3 "$here/plasma-personal.py"
if [[ -f $target ]] && cmp -s -- "$conf" "$target"; then
  printf 'Plasma fallback: already configured.\n'
  exit
fi
# Confirm that the embedded theme loads with the Qt6 greeter without taking
# over the real display or starting a login session.
runtime=$(mktemp -d)
trap 'rmdir -- "$runtime"' EXIT
rc=0
env XDG_RUNTIME_DIR="$runtime" QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software   timeout 5s /usr/bin/sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/breeze || rc=$?
[[ $rc == 124 ]] || die "Qt6 greeter preview exited ($rc); no login change made."
[[ ! -L $target ]] || die "Unexpected symlink $target."
if [[ -e $target ]]; then
  cmp -s -- <(sed 's/^Current=breeze$/Current=/' "$conf") "$target" ||
    die "Unexpected $target; left it unchanged."
fi
sudo install -o root -g root -m 0644 -- "$conf" "$target"
cmp -s -- "$conf" "$target" || die 'Cannot verify the SDDM configuration write.'
printf 'Plasma fallback: session picker configured for the next SDDM start.\n'
