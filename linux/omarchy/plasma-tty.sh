#!/usr/bin/env bash
# Launch KDE Plasma on Wayland from a locally authenticated Linux console.
set -euo pipefail

die() { printf 'plasma-tty: %s\n' "$*" >&2; exit 1; }

case "${1-}" in
  -h|--help)
    printf '%s\n' 'Usage: bash plasma-tty.sh [--check]' \
      'From a local Ctrl+Alt+F3 console, log in as your normal user and run without sudo.' \
      '--check checks the installed Plasma launchers without starting a session.'
    exit 0 ;;
  --check|'') (($# <= 1)) || die 'See --help.' ;;
  *) die 'See --help.' ;;
esac

wrapper=/usr/lib/plasma-dbus-run-session-if-needed
plasma=/usr/bin/startplasma-wayland
[[ -x "$wrapper" && -x "$plasma" ]] ||
  die 'Plasma Wayland is not installed. Install the Plasma fallback from dotfiles first.'
if [[ ${1-} == --check ]]; then
  printf '%s\n' 'Plasma Wayland launchers found. No session was started.'
  exit 0
fi

(( EUID != 0 )) || die 'Log in to the TTY as your normal user and run without sudo.'
console=$(tty 2>/dev/null) || die 'Run this from a local Linux TTY, not SSH or a desktop terminal.'
[[ "$console" =~ ^/dev/tty[1-9][0-9]*$ && -z ${SSH_CONNECTION-} && -z ${SSH_TTY-} ]] ||
  die 'Run this from a local Linux TTY, not SSH or a desktop terminal.'
[[ -z ${DISPLAY-} && -z ${WAYLAND_DISPLAY-} ]] ||
  die 'A desktop environment is already set in this shell. Log in directly on a local TTY.'
[[ -n ${XDG_RUNTIME_DIR-} && -d "$XDG_RUNTIME_DIR" && -O "$XDG_RUNTIME_DIR" ]] ||
  die 'No user runtime directory. Log in directly on the TTY rather than using su or sudo.'
command -v pgrep >/dev/null || die 'pgrep is required to check for an existing desktop.'
if pgrep -u "$EUID" -x 'Hyprland|kwin_wayland|kwin_x11|Xorg' >/dev/null; then
  die 'A desktop is still running for this user. Save your work and log out of it first.'
else
  result=$?
  (( result == 1 )) || die 'Could not verify that no desktop is running.'
fi

export XDG_SESSION_TYPE=wayland
export DESKTOP_SESSION=plasma
export XDG_SESSION_DESKTOP=KDE
export XDG_CURRENT_DESKTOP=KDE
exec "$wrapper" "$plasma"
