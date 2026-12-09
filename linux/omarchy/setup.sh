#!/usr/bin/env bash
set -euo pipefail
umask 077
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
root_dir="$(cd -- "$here/../.." && pwd -P)"
neighbor="$(dirname -- "$root_dir")"
private="$neighbor/dotfiles-private"
kit_branch=refs/heads/omarchy-kit-4.5.0
archive_tmp= profile_tmp= scratch=
cleanup() {
  if [[ -n $scratch ]]; then
    [[ ! -d $scratch/keyring ]] || sudo rm -rf -- "$scratch/keyring"
    rm -rf -- "$scratch"
  fi
  [[ -z $archive_tmp ]] || rm -rf -- "$archive_tmp"
  [[ -z $profile_tmp ]] || rm -rf -- "$profile_tmp"
}
trap cleanup EXIT
bundle= data= bootstrap= profile= snapshot= proxy= dry=0 cua=auto plasma=auto vnc=0 input_method_only=0
die() { printf 'Omarchy: %s\n' "$*" >&2; exit 1; }
log() { printf 'Omarchy: %s\n' "$*"; }
while (($#)); do
  case "$1" in
    --bundle|--clash-profile|--clash-state|--proxy-url)
      (($# > 1)) && [[ -n $2 ]] || die "$1 requires a value"
      case "$1" in
        --bundle) bundle=$2;; --clash-profile) profile=$2;; --clash-state) snapshot=$2;; --proxy-url) proxy=$2;;
      esac
      shift;;
    --input-method-only) input_method_only=1;;
    --dry-run) dry=1;; --install-cua) cua=on;; --skip-cua) cua=off;; --install-plasma) plasma=on;; --skip-plasma) plasma=off;; --install-wayvnc) vnc=1;; *) die "unknown option: $1";;
  esac
  shift
done

[[ $(id -u) != 0 ]] || die "Run as the target desktop user, not root."
command -v pacman >/dev/null || die "Pacman is required."
read -r _ omarchy_ver < <(pacman -Q omarchy) || die "An installed Omarchy is required."
if ((input_method_only)); then
  [[ -z $bundle && -z $profile && -z $snapshot && -z $proxy && $cua == auto && $plasma == auto && $vnc == 0 ]] ||
    die "--input-method-only cannot be combined with full restore options."
  pacman -Q fcitx5 >/dev/null || die "Enable Omarchy's input method before applying the shortcuts."
  args=(--input-method-only)
  ((!dry)) || args+=(--dry-run)
  exec python3 "$here/restore.py" "${args[@]}"
fi
[[ $omarchy_ver == 4.5.0-* && $(uname -m) == x86_64 ]] || die "Overlays are qualified only for Omarchy 4.5.0 x86_64; review compatibility first."
if [[ -n $proxy ]]; then
  [[ $proxy =~ ^http://(127\.0\.0\.1|localhost):[0-9]{1,5}/?$ ]] || die "Proxy must be an HTTP endpoint on loopback."
fi
# Two adjacent repos are sufficient: prefer a local (USB) kit to any Git operation.
if [[ -z $profile && -z $snapshot && -f $private/clash/config.yaml && ! -L $private/clash/config.yaml ]]; then
  profile="$private/clash/config.yaml"
fi
plain_private="$neighbor/dotfiles-private.git.bundle"
encrypted_private="$plain_private.gpg"
load_bundle_profile() {
  local input=$1
  git init --quiet --bare "$profile_tmp/private.git"
  git -c protocol.allow=never -c protocol.file.allow=always --git-dir="$profile_tmp/private.git" \
    fetch --quiet --no-tags --no-recurse-submodules -- "$input" refs/heads/main ||
    die 'Local backup does not contain the expected private main branch.'
  profile="$profile_tmp/clash.yaml"
  git --git-dir="$profile_tmp/private.git" show FETCH_HEAD:clash/config.yaml > "$profile" ||
    die 'Clash config is missing from the local private backup.'
  rm -rf -- "$profile_tmp/private.git"
}
if [[ -z $profile && -z $snapshot ]]; then
  if [[ -e $plain_private || -L $plain_private ]]; then
    [[ -s $plain_private && -f $plain_private && ! -L $plain_private ]] || die 'Invalid local private Git bundle.'
    profile_tmp=$(mktemp -d /dev/shm/omarchy-private.XXXXXXXX)
    log 'Using the adjacent private Git bundle without a password.'
    load_bundle_profile "$plain_private"
  elif [[ -e $encrypted_private || -L $encrypted_private ]]; then
    [[ -f $encrypted_private && ! -L $encrypted_private ]] || die 'Invalid encrypted private backup.'
    if ((dry)); then
      log 'Found encrypted private backup; dry run does not ask for its passphrase.'
    else
      profile_tmp=$(mktemp -d /dev/shm/omarchy-private.XXXXXXXX)
      log 'Unlock the encrypted private backup locally to restore only Clash config.'
      gpg --output "$profile_tmp/private.bundle" --decrypt -- "$encrypted_private" ||
        die 'Could not unlock the private backup.'
      load_bundle_profile "$profile_tmp/private.bundle"
      rm -f -- "$profile_tmp/private.bundle"
    fi
  elif [[ -f $neighbor/RECOVERY.txt ]]; then
    if ((dry)); then
      log 'Dated backup has no private Git bundle; this preflight checks public files only.'
    else
      die 'Dated backup is missing its private Git bundle. Complete the backup on the source machine first.'
    fi
  fi
fi
app_home="${XDG_DATA_HOME:-$HOME/.local/share}/io.github.clash-verge-rev.clash-verge-rev"
if [[ -z $bundle ]]; then
  for candidate in "$neighbor/omarchy-kit" "$private/omarchy-kit"; do
    if [[ -e $candidate || -L $candidate ]]; then
      [[ -d $candidate && ! -L $candidate ]] || die 'Invalid local Omarchy kit directory.'
      bundle=$candidate
      log 'Using the adjacent offline kit.'
      break
    fi
  done
fi
if [[ -z $bundle ]]; then
  local_archive=
  for candidate in "$neighbor" "$private"; do
    if [[ -e $candidate/omarchy-kit.tar.gz || -L $candidate/omarchy-kit.tar.gz ]]; then
      [[ -f $candidate/omarchy-kit.tar.gz && ! -L $candidate/omarchy-kit.tar.gz &&
         -f $candidate/SHA256SUMS && ! -L $candidate/SHA256SUMS ]] || die 'Invalid adjacent kit archive or checksum.'
      local_archive=$candidate
      break
    fi
  done
  if [[ -n $local_archive ]]; then
    archive_tmp=$(mktemp -d)
    log 'Using the adjacent offline kit archive.'
    bundle=$(python3 "$here/unpack-kit.py" "$local_archive" "$archive_tmp")
  elif [[ -f $neighbor/RECOVERY.txt || -e $plain_private || -e $encrypted_private ]]; then
    die 'Dated backup has no local Omarchy kit; no Git remote was contacted.'
  elif [[ -e $private/.git ]] && git -C "$private" remote get-url origin >/dev/null 2>&1; then
    archive_tmp=$(mktemp -d)
    log 'Fetching the pinned kit branch from the adjacent private repo origin.'
    origin=$(git -C "$private" remote get-url origin)
    git init --bare --quiet "$archive_tmp/git"
    fetch_git=(git -C "$private" --git-dir="$archive_tmp/git")
    transport=(--depth=1)
    [[ $origin != /* && $origin != ./* && $origin != ../* ]] || transport=()
    "${fetch_git[@]}" fetch --no-tags --no-recurse-submodules "${transport[@]}" -- "$origin" "$kit_branch" ||
      die 'Kit branch unavailable; use the dated offline backup beside the two repositories.'
    [[ $("${fetch_git[@]}" ls-tree --name-only FETCH_HEAD | LC_ALL=C sort) == $'SHA256SUMS\nomarchy-kit.tar.gz' ]] ||
      die 'The private kit branch does not have the expected two files.'
    "${fetch_git[@]}" show FETCH_HEAD:SHA256SUMS > "$archive_tmp/SHA256SUMS"
    "${fetch_git[@]}" show FETCH_HEAD:omarchy-kit.tar.gz > "$archive_tmp/omarchy-kit.tar.gz"
    bundle=$(python3 "$here/unpack-kit.py" "$archive_tmp" "$archive_tmp")
  elif ! pacman -Q clash-verge-rev mihomo clash-geoip >/dev/null 2>&1 ||
       [[ -n $profile && ! -d $app_home ]]; then
    die 'No offline kit beside the repositories and no private Git origin to fetch it from.'
  fi
fi
[[ -z $profile || -s $profile ]] || die "The private Clash profile is missing or empty."
[[ -z $snapshot || -d $snapshot ]] || die "The private Clash snapshot is missing."
[[ -z $profile || -z $snapshot ]] || die "Choose --clash-profile or --clash-state, not both."

shopt -s nullglob
packages=() keyring= has_clash=0 has_geoip=0 has_core=0 has_zsh=0
if [[ -n $bundle ]]; then
  bundle="$(cd -- "$bundle" && pwd -P)" || die 'Bundle directory not found.'
  extras="$bundle/EXTRAS.sha256"
  if [[ -e $extras ]]; then
    while read -r hash name extra; do
      [[ $hash =~ ^[a-fA-F0-9]{64}$ && -z $extra ]] || die 'Unexpected entry in extras manifest.'
      case "$name" in
        clash-data/Country.mmdb|clash-data/geoip.dat|clash-data/geosite.dat|trust/archlinuxcn-bootstrap.asc) ;;
        *) die "Unexpected bundle asset: $name";;
      esac
      [[ -f $bundle/$name && ! -L $bundle/$name ]] || die "Missing or symlinked bundle asset: $name."
    done < "$extras"
    (cd -- "$bundle" && sha256sum --check --strict --status EXTRAS.sha256) || die 'Bundle assets checksum verification failed.'
    for name in clash-data/Country.mmdb clash-data/geoip.dat clash-data/geosite.dat; do
      grep -Fq "  $name" "$extras" || die "Missing checksum for $name."
    done
    grep -Fq '  trust/archlinuxcn-bootstrap.asc' "$extras" || die 'Missing bootstrap key checksum.'
    data="$bundle/clash-data"
    bootstrap="$bundle/trust/archlinuxcn-bootstrap.asc"
  fi
  pkgdir="$(cd -- "$bundle/packages" && pwd -P)" || die 'Missing bundle packages directory.'
  [[ -s $pkgdir/SHA256SUMS ]] || die "Missing package checksum manifest."
  declare -A known=()
  while read -r hash name extra; do
    [[ $hash =~ ^[a-fA-F0-9]{64}$ && $name =~ ^[A-Za-z0-9@+_.:-]+\.pkg\.tar\.zst(\.sig)?$ && -z $extra ]] || die 'Unexpected entry in checksum manifest.'
    [[ ! ${known[$name]+found} && -f $pkgdir/$name && ! -L $pkgdir/$name ]] || die "Duplicate, missing, or symlinked package input: $name"
    known[$name]=1
  done < "$pkgdir/SHA256SUMS"
  (cd -- "$pkgdir" && sha256sum --check --strict --status SHA256SUMS) || die "Bundle checksum verification failed."
  declare -A pkg_names=()
  for package in "$pkgdir"/*.pkg.tar.zst; do
    file=${package##*/}
    [[ ${known[$file]+found} && ${known[$file.sig]+found} ]] || die "Missing signed manifest entries for $file"
    read -r name candidate < <(pacman -Qp -- "$package") || die "Invalid archive: $file"
    [[ ! ${pkg_names[$name]+found} ]] || die "Multiple bundle versions of $name."
    pkg_names[$name]=1
    case "$name" in
      archlinuxcn-keyring) keyring=$package; continue;;
      clash-verge-rev) has_clash=1;;
      clash-geoip) has_geoip=1;;
      mihomo) has_core=1;;
      zsh) has_zsh=1;;
    esac
    if read -r _ installed < <(pacman -Q "$name" 2>/dev/null); then
      [[ $(vercmp "$candidate" "$installed") -gt 0 ]] || continue
      die "Bundle would change installed $name; use a matching kit or review the upgrade separately."
    fi
    packages+=("$package")
  done
  ((has_clash && has_geoip && has_core)) && [[ -n $keyring ]] || die "Bundle needs Clash Verge, Mihomo, GeoIP and archlinuxcn-keyring."
  log "Bundle checksums verified; ${#packages[@]} missing packages. Pacman enforces signatures at installation."
elif ! pacman -Q clash-verge-rev mihomo clash-geoip >/dev/null 2>&1; then
  die 'Clash packages missing; rerun with --bundle DIR (no AUR/download fallback).'
fi

if ! pacman -Q zsh >/dev/null 2>&1 && (( ! has_zsh )); then
  die 'Zsh is not installed and the selected kit predates shell recovery. Use the updated signed Omarchy kit.'
fi

if ((!dry && ${#packages[@]})); then
  declare -A bundled=()
  for package in "${packages[@]}"; do
    read -r name _ < <(pacman -Qp -- "$package")
    bundled[$name]=1
  done
  for dep in webkit2gtk-4.1 libayatana-appindicator gtk3 zstd glibc bash; do
    pacman -T "$dep" >/dev/null 2>&1 || [[ ${bundled[$dep]+present} ]] ||
      die "Missing stock dependency $dep; add the compatible signed package and its dependencies to the bundle."
  done
  scratch=$(mktemp -d)
  strict_conf=$scratch/pacman.conf
  local_gpg=$scratch/keyring
  cat > "$strict_conf" <<'CONF'
[options]
Architecture = auto
SigLevel = Required TrustedOnly
LocalFileSigLevel = Required TrustedOnly
CONF
  if ! pacman -Q archlinuxcn-keyring >/dev/null 2>&1; then
    pinned='B5971F2C5C10A9A08C60030F786C63F330D7CB92'
    keyring_sha='f8ed39c21babdf8fccfc36f603bc6d99c808332238d7e5297714a0f1f624e17a'
    [[ -n $bootstrap ]] || die 'Missing the fingerprint-pinned Arch Linux CN bootstrap key.'
    [[ $(sha256sum "$keyring" | cut -d' ' -f1) == "$keyring_sha" ]] ||
      die 'Arch Linux CN keyring bundle version changed; update pinned signature verification deliberately.'
    pub_check=$scratch/pubkey
    mkdir -m 700 "$pub_check"
    found=$(gpg --batch --homedir "$pub_check" --with-colons --show-keys -- "$bootstrap" |
      awk -F: '$1=="pub"{next_fpr=1} next_fpr && $1=="fpr"{print $10;next_fpr=0}')
    [[ $found == "$pinned" ]] || die 'Unexpected Arch Linux CN bootstrap fingerprint.'
    gpg --batch --homedir "$pub_check" --import -- "$bootstrap" >/dev/null 2>&1
    gpg --batch --homedir "$pub_check" --verify "$keyring.sig" "$keyring" >/dev/null 2>&1 ||
      die 'Pinned Arch Linux CN keyring signature did not verify.'
    sudo pacman-key --gpgdir "$local_gpg" --init
    sudo pacman-key --gpgdir "$local_gpg" --populate archlinux omarchy
    sudo pacman-key --gpgdir "$local_gpg" --add "$bootstrap"
    sudo pacman-key --gpgdir "$local_gpg" --lsign-key "$pinned"
    sudo pacman --config "$strict_conf" --gpgdir "$local_gpg" -U --needed -- "$keyring"
  else
    sudo pacman-key --gpgdir "$local_gpg" --init
    sudo pacman-key --gpgdir "$local_gpg" --populate archlinux omarchy
  fi
  sudo pacman-key --gpgdir "$local_gpg" --populate archlinuxcn
  sudo pacman --config "$strict_conf" --gpgdir "$local_gpg" -U --needed -- "${packages[@]}"
fi

case "$dry" in
  1) log 'Dry run: no installs, proxy changes or overlay writes.';;
  *) log 'Clash packages present; installing user-only overlays without restarting the desktop.';;
esac

overlay_args=()
[[ -z $data ]] || overlay_args+=(--clash-data "$data")
[[ -z $profile ]] || overlay_args+=(--clash-profile "$profile")
[[ -z $snapshot ]] || overlay_args+=(--clash-state "$snapshot")
((!dry)) || overlay_args+=(--dry-run)
python3 "$here/restore.py" "${overlay_args[@]}"

if [[ -n $proxy ]]; then
  if ((!dry)); then
    curl --silent --show-error --fail --connect-timeout 5 --max-time 12 --noproxy '' --proxy "$proxy" -o /dev/null https://github.com/ ||
      die 'Clash proxy not usable yet; start/configure Clash Verge and rerun with --proxy-url.'
  fi
  export http_proxy=$proxy https_proxy=$proxy HTTP_PROXY=$proxy HTTPS_PROXY=$proxy
else
  log 'Start Clash Verge and select the restored profile. To continue the online restore, rerun with --proxy-url http://127.0.0.1:7897.'
fi

if [[ $plasma == on || ( $plasma == auto && -n $proxy ) ]]; then
  log 'Plasma fallback: install Plasma, Konsole and Dolphin, then enable the Breeze Qt6 SDDM session picker with autologin off.'
  if ((!dry)); then
    bash "$here/plasma-fallback.sh"
  fi
elif [[ $plasma == auto ]]; then
  log 'Plasma fallback is installed in the online phase, not during the offline bootstrap.'
fi

if [[ $cua == on || ( $cua == auto && -n $proxy ) ]]; then
  log 'CUA: install missing packages and enable local input on Hyprland login; no system upgrade.'
  if ((!dry)); then
    mapfile -t missing < <(for pkg in cua-driver-bin cua-hyprland-plugin; do pacman -Q "$pkg" >/dev/null 2>&1 || echo "$pkg"; done)
    if ((${#missing[@]})); then
      # Print/resolve first and block any replacement of already installed packages.
      names=$(pacman -Sp --needed --print-format '%n' -- "${missing[@]}") || die "Cannot resolve CUA from the current repos."
      while IFS= read -r name; do
        [[ -z $name ]] || ! pacman -Q "$name" >/dev/null 2>&1 || die "CUA would replace installed $name; review ABI first."
      done <<< "$names"
      cua_sudo=(sudo)
      [[ -z $proxy ]] || cua_sudo+=(--preserve-env=http_proxy,https_proxy,HTTP_PROXY,HTTPS_PROXY)
      "${cua_sudo[@]}" pacman -S --needed -- "${missing[@]}"
    fi
    python3 "$here/cua-setup.py" enable
    if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && command -v hyprctl >/dev/null; then
      hyprctl reload || log 'CUA configured; it will be loaded at the next Hyprland login.'
    fi
  fi
elif [[ $cua == auto ]]; then
  log 'CUA is installed in the online phase, not during the offline bootstrap.'
fi

if ((vnc)); then
  log 'WayVNC: install from synced repositories if missing and enable only in a graphical session.'
  if ((!dry)); then
    if ! pacman -Q wayvnc >/dev/null 2>&1; then
      names=$(pacman -Sp --needed --print-format '%n' -- wayvnc) || die 'Cannot resolve WayVNC.'
      while IFS= read -r name; do
        [[ -z $name ]] || ! pacman -Q "$name" >/dev/null 2>&1 || die "WayVNC would replace installed $name."
      done <<< "$names"
      sudo --preserve-env=http_proxy,https_proxy,HTTP_PROXY,HTTPS_PROXY pacman -S --needed -- wayvnc
    fi
    bash "$here/wayvnc.sh" install
  fi
fi
