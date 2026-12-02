#!/usr/bin/env bash
# Exercise the same canonical invocation from both repo layouts, no GitHub.
set -euo pipefail
umask 077
[[ $# == 1 ]] || { echo "Usage: bash $0 KIT" >&2; exit 2; }
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
kit=$(realpath -- "$1")
dir=$(mktemp -d)
trap 'rm -rf -- "$dir"' EXIT
git_init() { git -C "$1" init -q; git -C "$1" config user.name Test; git -C "$1" config user.email test@example.invalid; }
mkdir -p "$dir/remote" "$dir/sibling/dotfiles" "$dir/usb/dotfiles"
git_init "$dir/remote"
mkdir -p "$dir/remote/clash"
cat > "$dir/remote/clash/config.yaml" <<'YAML'
mixed-port: 7897
allow-lan: false
mode: rule
log-level: error
rules:
  - MATCH,DIRECT
YAML
git -C "$dir/remote" add clash/config.yaml
git -C "$dir/remote" commit -qm 'test private main (synthetic)'
git -C "$dir/remote" branch -M main
git clone -q -- "$dir/remote" "$dir/sibling/dotfiles-private"
git -C "$dir/remote" checkout -q --orphan omarchy-kit-4.5.0
git -C "$dir/remote" rm -qr --cached clash
tar -C "$kit" -czf "$dir/remote/omarchy-kit.tar.gz" BASELINE.txt EXTRAS.sha256 packages trust clash-data
(cd -- "$dir/remote"; sha256sum omarchy-kit.tar.gz > SHA256SUMS)
git -C "$dir/remote" add omarchy-kit.tar.gz SHA256SUMS
git -C "$dir/remote" commit -qm 'signed kit archive'
for mode in sibling usb; do
  at=$dir/$mode
  install -Dm644 "$root/setup.sh" "$at/dotfiles/setup.sh"
  mkdir -p "$at/dotfiles/linux"
  cp -r -- "$root/linux/omarchy" "$at/dotfiles/linux/omarchy"
  export XDG_CONFIG_HOME=$at/config XDG_DATA_HOME=$at/data XDG_STATE_HOME=$at/state
  for path in hypr/hyprland.lua omarchy/shell.json fcitx5/config; do
    install -Dm644 "/usr/share/omarchy/config/$path" "$XDG_CONFIG_HOME/$path"
  done
  if [[ $mode == usb ]]; then
    mkdir -p "$at/omarchy-kit"
    cp -r -- "$kit"/{EXTRAS.sha256,packages,trust,clash-data} "$at/omarchy-kit/"
    # Work around interactive pinentry only for this known synthetic fixture.
    mkdir -pm700 "$dir/gnupg" "$dir/bin"
    export GNUPGHOME=$dir/gnupg
    git -C "$dir/remote" bundle create "$dir/test.bundle" main
    gpg --quiet --batch --pinentry-mode loopback --passphrase test-fixture       --symmetric --output "$at/dotfiles-private.git.bundle.gpg" "$dir/test.bundle"
    cp -- "$dir/test.bundle" "$at/dotfiles-private.git.bundle"
    mkdir "$dir/deny-gpg"
    printf '#!/bin/bash\nprintf "%s\\n" gpg-should-not-run >&2\nexit 99\n' > "$dir/deny-gpg/gpg"
    chmod 700 "$dir/deny-gpg/gpg"
    out=$(PATH="$dir/deny-gpg:$PATH" GIT_ALLOW_PROTOCOL=file GIT_TERMINAL_PROMPT=0 \
          bash "$at/dotfiles/setup.sh" --platform omarchy --dry-run </dev/null)
    [[ $out == *'Using the adjacent private Git bundle without a password.'* &&
       $out == *'Using the adjacent offline kit.'* && $out == *'Local Clash profile selected'* &&
       $out != *'Fetching the pinned kit branch'* ]]
    rm -- "$at/dotfiles-private.git.bundle"
    printf 'PASS: plaintext USB source without password or remote Git\n'
    real_gpg=$(command -v gpg)
    printf '#!/bin/bash\nexec %q --batch --pinentry-mode loopback --passphrase test-fixture "$@"\n' "$real_gpg" > "$dir/bin/gpg"
    chmod +x "$dir/bin/gpg"
    out=$(bash "$at/dotfiles/setup.sh" --platform omarchy --dry-run)
    [[ $out == *'Found encrypted private backup'* && $out == *'Using the adjacent offline kit.'* &&
       $out != *'Fetching the pinned kit branch'* ]]
    out=$(PATH="$dir/bin:$PATH" bash "$at/dotfiles/setup.sh" --platform omarchy)
    [[ $out == *'Using the adjacent offline kit.'* && $out == *'Local Clash profile selected'* ]]
  else
    out=$(bash "$at/dotfiles/setup.sh" --platform omarchy --dry-run)
    [[ $out == *'Fetching the pinned kit branch'* && $out == *'Bundle checksums verified'* &&
       $out == *'Local Clash profile selected'* ]]
    [[ ! -e $at/dotfiles-private/.git/FETCH_HEAD ]]
  fi
  printf 'PASS: %s source\n' "$mode"
done
