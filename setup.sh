#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ACTION="setup"
PLATFORM=""
COMMON_ONLY=0
PLATFORM_ONLY=0
DRY_RUN=0
KEEP_GOING=0
OMARCHY_ARGS=()

usage() {
  cat <<'EOF'
Usage: ./setup.sh [options]

Options:
  --bundle DIR           Omarchy offline bundle root
  --clash-profile FILE   Stage a local private Clash profile (Omarchy)
  --clash-state DIR      Restore a complete private Clash profile snapshot (Omarchy)
  --proxy-url URL        Use an already running local Clash proxy (Omarchy)
  --install-cua          Install and enable local CUA, including on a direct connection (Omarchy)
  --skip-cua             Skip CUA in the online restore phase (Omarchy)
  --install-plasma       Install Plasma and the SDDM session picker (Omarchy)
  --skip-plasma          Skip the Plasma fallback in the online phase (Omarchy)
  --install-wayvnc       Restore Tailscale-only WayVNC (Omarchy)
  --input-method-only    Apply only the Fcitx5 shortcuts (Omarchy)
  --common-only          Set up only common modules
  --platform-only        Set up only platform modules
  --platform linux|macos|omarchy Override platform detection
  --dry-run              Print actions without running them
  --keep-going           Continue after a module fails
  -h, --help             Show this help
EOF
}

detect_platform() {
  case "$(uname -s)" in
    Darwin) echo "macos" ;;
    Linux) echo "linux" ;;
    *)
      echo "unsupported"
      ;;
  esac
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bundle|--clash-profile|--clash-state|--proxy-url)
      [[ $# -gt 1 && -n "$2" && "$2" != --* ]] || { echo "Missing value for $1" >&2; exit 2; }
      OMARCHY_ARGS+=("$1" "$2")
      shift 2
      ;;
    --install-cua|--skip-cua|--install-plasma|--skip-plasma|--install-wayvnc|--input-method-only)
      OMARCHY_ARGS+=("$1")
      shift
      ;;
    --common-only)
      COMMON_ONLY=1
      shift
      ;;
    --platform-only)
      PLATFORM_ONLY=1
      shift
      ;;
    --platform)
      PLATFORM="${2:-}"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --keep-going)
      KEEP_GOING=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ "$COMMON_ONLY" == "1" && "$PLATFORM_ONLY" == "1" ]]; then
  echo "--common-only and --platform-only cannot be used together" >&2
  exit 1
fi

if [[ -z "$PLATFORM" ]]; then
  PLATFORM="$(detect_platform)"
fi

if [[ "$PLATFORM" == omarchy ]]; then
  [[ "$COMMON_ONLY" != 1 ]] || { echo "Omarchy deliberately does not run the common module list" >&2; exit 2; }
  [[ "$DRY_RUN" != 1 ]] || OMARCHY_ARGS+=(--dry-run)
  exec bash "$ROOT_DIR/linux/omarchy/setup.sh" "${OMARCHY_ARGS[@]}"
elif (( ${#OMARCHY_ARGS[@]} )); then
  echo "Omarchy-specific options require --platform omarchy" >&2
  exit 2
fi

case "$PLATFORM" in
  linux|macos) ;;
  *)
    echo "Unsupported platform: $PLATFORM" >&2
    exit 1
    ;;
esac

run_list() {
  local list_path="$1"
  DOTFILES_DRY_RUN="$DRY_RUN" DOTFILES_KEEP_GOING="$KEEP_GOING" \
    "$ROOT_DIR/scripts/dotfiles-run-modules" "$ACTION" "$list_path"
}

if [[ "$COMMON_ONLY" != "1" ]]; then
  run_list "$ROOT_DIR/modules/$PLATFORM.txt"
fi

if [[ "$PLATFORM_ONLY" != "1" ]]; then
  run_list "$ROOT_DIR/modules/common.txt"
fi
