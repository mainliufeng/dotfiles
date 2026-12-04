#!/usr/bin/env bash
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
conf="$here/sddm-desktop-choice.conf"
target=/etc/sddm.conf.d/zz-local-desktop-choice.conf
die() { printf 'Plasma fallback: %s\n' "$*" >&2; exit 1; }
check_effective() {
  LC_ALL=C /usr/bin/sddm --example-config |
    awk -F= '
      /^\[/ { section=$0; next }
      section=="[Theme]" && $1=="Current" { theme=($2=="") }
      section=="[Autologin]" && $1=="User" { user=($2=="") }
      section=="[Autologin]" && $1=="Session" { session=($2=="") }
      section=="[Autologin]" && $1=="Relogin" { relogin=($2=="false") }
      END { exit !(theme && user && session && relogin) }'
}
[[ -d /etc/sddm.conf.d && -x /usr/bin/sddm-greeter-qt6 ]] || die 'Expected an installed Qt6 SDDM.'
[[ ! -L $target ]] || die "Refusing to follow $target."
if [[ -e $target ]]; then
  [[ -f $target ]] && cmp -s -- "$conf" "$target" || die "Existing $target differs; left it unchanged."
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
if [[ -f $target ]]; then
  check_effective || die 'Existing login settings override the session picker.'
  printf 'Plasma fallback: already configured.\n'
  exit
fi
# Confirm that the embedded theme loads with the Qt6 greeter without taking
# over the real display or starting a login session.
runtime=$(mktemp -d)
trap 'rmdir -- "$runtime"' EXIT
rc=0
env XDG_RUNTIME_DIR="$runtime" QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software   timeout 5s /usr/bin/sddm-greeter-qt6 --test-mode || rc=$?
[[ $rc == 124 ]] || die "Qt6 greeter preview exited ($rc); no login change made."
[[ ! -e $target && ! -L $target ]] || die "Unexpected $target; left it unchanged."
sudo install -o root -g root -m 0644 -- "$conf" "$target"
if ! check_effective; then
  if cmp -s -- "$conf" "$target"; then sudo rm -- "$target"; fi
  die 'Other SDDM settings took precedence; rolled back the new drop-in.'
fi
printf 'Plasma fallback: session picker configured for the next SDDM start.\n'
