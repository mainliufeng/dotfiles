#!/usr/bin/env bash
# Build the dated public backup, then seal all private Git refs locally.
set -euo pipefail
umask 077
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
neighbor=$(dirname -- "$repo")
private="$neighbor/dotfiles-private"
dest=${2:-/run/media/$USER/MYDISK/2026-12-02-omarchy-dotfiles}
kit=${3:-$HOME/Backups/omarchy-kit}
kit_ref=omarchy-kit-4.5.0
stage= scratch= cipher=
die() { printf 'Omarchy backup: %s\n' "$*" >&2; exit 1; }
cleanup() {
  [[ -z $stage ]] || rm -rf -- "$stage"
  [[ -z $scratch ]] || rm -rf -- "$scratch"
  [[ -z $cipher ]] || rm -f -- "$cipher"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
publish() {
  mv -T --no-clobber -- "$1" "$2"
  [[ ! -e $1 ]] || die "Destination already exists: $2"
}

case "${1:-}" in
  --prepare)
    (($# <= 3)) || die 'Usage: backup.sh --prepare [DATE_DIRECTORY [KIT_DIRECTORY]]'
    [[ ! -e $dest && ! -L $dest ]] || die 'The dated directory already exists; no files were overwritten.'
    [[ $(git -C "$repo" rev-parse --is-shallow-repository) == false ]] || die 'A full public Git clone is required.'
    commit=$(git -C "$repo" rev-parse refs/heads/main)
    checkout_paths=(setup.sh linux/omarchy/{LICENSE.omarchy,README.md,overlay,restore.py,setup.sh,unpack-kit.py})
    [[ $(git -C "$repo" ls-tree -r "$commit" -- "${checkout_paths[@]}" | awk '$1 != "100644" && $1 != "100755" { print }') == '' ]] ||
      die 'The public portable subset must only contain regular files.'
    stage=$(mktemp -d "$(dirname -- "$dest")/.omarchy-backup.XXXXXXXX")
    mkdir -p -- "$stage/dotfiles" "$stage/omarchy-kit"/{packages,trust,clash-data}
    git -C "$repo" bundle create "$stage/dotfiles.git.bundle" --all
    git -C "$repo" bundle verify "$stage/dotfiles.git.bundle" >/dev/null 2>&1 ||
      die 'Could not verify the public Git bundle.'
    git -C "$repo" archive "$commit" -- "${checkout_paths[@]}" | tar -xf - -C "$stage/dotfiles"
    [[ -f $stage/dotfiles/linux/omarchy/unpack-kit.py ]] || die 'The committed public recovery entry is missing.'
    printf '%s\n' "$commit" > "$stage/DOTFILES-COMMIT"

    shopt -s nullglob
    for item in BASELINE.txt EXTRAS.sha256 packages/SHA256SUMS trust/archlinuxcn-bootstrap.asc \
                clash-data/{Country.mmdb,geoip.dat,geosite.dat}; do
      [[ -f $kit/$item && ! -L $kit/$item ]] || die "Missing kit file: $item"
      cp -- "$kit/$item" "$stage/omarchy-kit/$item"
    done
    archives=("$kit"/packages/*.pkg.tar.zst)
    ((${#archives[@]})) || die 'No signed packages found.'
    for item in "${archives[@]}"; do
      [[ -f $item && ! -L $item && -f $item.sig && ! -L $item.sig ]] || die 'Missing package or detached signature.'
      cp -- "$item" "$item.sig" "$stage/omarchy-kit/packages/"
    done
    (cd -- "$stage/omarchy-kit" && sha256sum --check --strict --status EXTRAS.sha256 &&
      cd packages && sha256sum --check --strict --status SHA256SUMS) ||
      die 'Kit checksums failed.'

    if command -v git-lfs >/dev/null; then
      media=$(git -C "$repo" lfs env | sed -n 's/^LocalMediaDir=//p')
      git -C "$repo" lfs ls-files --all --long | awk '{print $1}' | LC_ALL=C sort -u > "$stage/.lfs-oids"
      while read -r oid; do
        [[ $oid =~ ^[a-f0-9]{64}$ ]] || die 'Invalid public LFS object ID.'
        path="${oid:0:2}/${oid:2:2}/$oid"
        if [[ -f $media/$path && $(sha256sum -- "$media/$path" | cut -d' ' -f1) == "$oid" ]]; then
          mkdir -p -- "$stage/dotfiles-lfs/objects/${path%/*}"
          cp -- "$media/$path" "$stage/dotfiles-lfs/objects/$path"
        else
          printf '%s\n' "$oid" >> "$stage/DOTFILES-LFS-MISSING"
        fi
      done < "$stage/.lfs-oids"
      rm -- "$stage/.lfs-oids"
    else
      printf 'Git LFS was unavailable on the source machine.\n' > "$stage/DOTFILES-LFS-MISSING"
    fi

    cat > "$stage/RECOVERY.txt" <<'RECOVERY'
From this dated directory, the recovery entry is:
  bash dotfiles/setup.sh --platform omarchy
Add --dry-run for a preflight without installing. The private backup is ready
only when dotfiles-private.git.bundle.gpg is present. Keep its passphrase off
this drive. The public worktree is a portable entry, not a Git clone.
Public Git refs and object history are in dotfiles.git.bundle. Cached public
LFS payloads, if any, are in dotfiles-lfs/objects and can be copied into a
restored repository's .git/lfs/objects. DOTFILES-LFS-MISSING lists any gaps.
Submodule repositories are separate and are not included.
RECOVERY
    (cd -- "$stage" && find . -type f ! -name .manifest -print0 |
      LC_ALL=C sort -z | xargs -0 sha256sum > .manifest)
    mv -- "$stage/.manifest" "$stage/SHA256SUMS"
    (cd -- "$stage" && sha256sum --check --strict --status SHA256SUMS)
    publish "$stage" "$dest"
    stage=
    sync -f -- "$dest"
    printf 'Public backup and signed local kit ready: %s\n' "$dest"
    printf 'Set the private backup passphrase locally with the --seal command.\n'
    ;;
  --seal)
    (($# <= 2)) || die 'Usage: backup.sh --seal [DATE_DIRECTORY]'
    [[ -d $dest && ! -L $dest && -f $dest/SHA256SUMS ]] || die 'The prepared dated backup is missing.'
    dest=$(realpath -- "$dest")
    [[ ! -e $dest/dotfiles-private.git.bundle.gpg && ! -L $dest/dotfiles-private.git.bundle.gpg ]] ||
      die 'An encrypted private backup already exists; it was not overwritten.'
    (cd -- "$dest" && sha256sum --check --strict --status SHA256SUMS) || die 'Public dated backup failed its checksum.'
    [[ $(git -C "$private" rev-parse --is-shallow-repository) == false ]] || die 'A full adjacent private Git clone is required.'
    kit_rev=$(git -C "$private" rev-parse --verify "refs/remotes/origin/$kit_ref^{commit}") ||
      die 'The verified kit branch is not cached in the adjacent private clone.'
    scratch=$(mktemp -d /dev/shm/omarchy-seal.XXXXXXXX)
    git clone --quiet --mirror --shared -- "$private" "$scratch/source.git" 2>/dev/null ||
      die 'Could not stage the private Git refs in memory.'
    if git -C "$scratch/source.git" show-ref --verify --quiet "refs/heads/$kit_ref"; then
      [[ $(git -C "$scratch/source.git" rev-parse "refs/heads/$kit_ref") == "$kit_rev" ]] ||
        die 'The local and verified remote kit refs disagree.'
    else
      git -C "$scratch/source.git" update-ref "refs/heads/$kit_ref" "$kit_rev"
    fi
    cipher=$(mktemp "$dest/.private-cipher.XXXXXXXX")
    if tty -s; then GPG_TTY=$(tty); export GPG_TTY; fi
    printf 'Set the backup passphrase in the local GPG prompt. Verification may prompt again.\n'
    git -C "$scratch/source.git" bundle create --quiet - --all |
      gpg --no-symkey-cache --yes --symmetric --cipher-algo AES256 --output "$cipher" ||
      die 'Private encryption did not complete.'
    gpg --no-symkey-cache --output "$scratch/verify.bundle" --decrypt -- "$cipher" ||
      die 'Private round-trip decryption did not complete.'
    git -C "$scratch/source.git" bundle verify "$scratch/verify.bundle" >/dev/null 2>&1 ||
      die 'The decrypted private Git bundle did not verify.'
    git clone --mirror --quiet -- "$scratch/verify.bundle" "$scratch/check.git" 2>/dev/null &&
      git -C "$scratch/check.git" fsck --full --no-reflogs >/dev/null 2>&1 &&
      git -C "$scratch/check.git" cat-file -e refs/heads/main:clash/config.yaml &&
      [[ $(git -C "$scratch/check.git" rev-parse "refs/heads/$kit_ref") == "$kit_rev" ]] ||
      die 'The private bundle could not restore the expected history and refs.'
    publish "$cipher" "$dest/dotfiles-private.git.bundle.gpg"
    cipher=
    sync -f -- "$dest"
    printf 'Encrypted private Git backup round-trip verified: %s/dotfiles-private.git.bundle.gpg\n' "$dest"
    ;;
  *) die 'Usage: backup.sh --prepare [DATE_DIRECTORY [KIT_DIRECTORY]] or backup.sh --seal [DATE_DIRECTORY]' ;;
esac
