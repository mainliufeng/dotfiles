#!/usr/bin/env bash
set -euo pipefail
umask 077
kit="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
die() { printf 'omarchy-kit: %s\n' "$*" >&2; exit 1; }
[[ $(id -u) != 0 ]] || die 'Run as your desktop user. The installer will request sudo when needed.'
if [[ ${1:-} == --help ]]; then
  printf '%s\n' 'bash install.sh [--dry-run] [--clash-profile /path/config.yaml] [--other setup flags]' \
    'bash install.sh --seal-profile [path/to/config.yaml]  # once, before reinstalling'
  exit
fi
if [[ ${1:-} == --seal-profile ]]; then
  (($# <= 2)) || die 'Too many arguments for --seal-profile.'
  source_profile=${2:-$HOME/dotfiles-private/clash/config.yaml}
  [[ -s $source_profile ]] || die 'Private Clash config not found.'
  [[ ! -e $kit/clash-profile.yaml.gpg && ! -L $kit/clash-profile.yaml.gpg ]] || die 'Encrypted profile already exists. Move it aside before creating a new snapshot.'
  stage="$(mktemp -d "$kit/.private-seed.XXXXXX")"
  trap 'rm -rf -- "$stage"' EXIT
  if [[ -t 0 ]]; then export GPG_TTY; GPG_TTY="$(tty)"; fi
  gpg --symmetric --cipher-algo AES256 --output "$stage/profile.gpg" -- "$source_profile"
  test -s "$stage/profile.gpg"
  mv -T --no-clobber -- "$stage/profile.gpg" "$kit/clash-profile.yaml.gpg"
  [[ ! -e $stage/profile.gpg ]] || die 'Not overwriting an existing encrypted profile.'
  printf '%s\n' 'Encrypted Clash profile saved. Keep the passphrase somewhere other than this drive.'
  exit
fi
[[ -s $kit/dotfiles-omarchy.tar.gz && -s $kit/INSTALLER.sha256 ]] || die 'Installer archive or checksum missing.'
(cd -- "$kit"; sha256sum --check --strict --status INSTALLER.sha256) || die 'Installer checksum failed.'
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
mkdir "$scratch/src"
tar -xzf "$kit/dotfiles-omarchy.tar.gz" -C "$scratch/src" --no-same-owner --no-same-permissions
has_profile=0
dry_run=0
for arg in "$@"; do
  case "$arg" in
    --clash-profile|--clash-state) has_profile=1 ;;
    --dry-run) dry_run=1 ;;
  esac
done
profile=()
if ((!has_profile)); then
  if [[ -s $HOME/dotfiles-private/clash/config.yaml ]]; then
    profile=(--clash-profile "$HOME/dotfiles-private/clash/config.yaml")
  elif [[ -s $kit/clash-profile.yaml.gpg && $dry_run == 0 ]]; then
    if [[ -t 0 ]]; then export GPG_TTY; GPG_TTY="$(tty)"; fi
    gpg --output "$scratch/profile.yaml" --decrypt "$kit/clash-profile.yaml.gpg"
    profile=(--clash-profile "$scratch/profile.yaml")
  elif ((!dry_run)); then
    app="${XDG_DATA_HOME:-$HOME/.local/share}/io.github.clash-verge-rev.clash-verge-rev"
    [[ -s $app/profiles.yaml ]] || die 'No private profile to seed: create the encrypted copy using --seal-profile before reinstalling, or supply --clash-profile.'
  fi
fi
bash "$scratch/src/setup.sh" --platform omarchy --bundle "$kit" "${profile[@]}" "$@"
