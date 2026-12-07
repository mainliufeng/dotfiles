#!/usr/bin/env bash
set -euo pipefail
umask 077
cfg=${XDG_CONFIG_HOME:-$HOME/.config}/wayvnc
case ${1:-run} in
  install)
    here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
    install -Dm755 "$here/wayvnc.sh" "$cfg/wayvnc-tailnet.sh"
    install -Dm644 "$here/wayvnc-tailnet.service" "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/wayvnc-session.service"
    systemctl --user daemon-reload
    systemctl --user enable wayvnc-session.service
    # A transient server from the initial setup may already be in use.
    if systemctl --user is-active --quiet graphical-session.target &&
       ! systemctl --user is-active --quiet wayvnc-tailnet.service; then
      systemctl --user start wayvnc-session.service
    fi
    exit ;;
  run) ;;
  *) exit 2 ;;
esac
ip=$(/usr/bin/tailscale ip -4)
[[ $ip =~ ^100\.([0-9]{1,3}\.){2}[0-9]{1,3}$ ]] || exit 1
IFS=. read -r _ second third fourth <<< "$ip"
((10#$second >= 64 && 10#$second <= 127 && 10#$third <= 255 && 10#$fourth <= 255)) || exit 1
[[ -n ${WAYLAND_DISPLAY:-} ]] || exit 1
# The address argument overrides the saved config so a new machine can use its own tailnet IP.
if [[ ! -e $cfg/config && ! -L $cfg/config ]]; then
  tmp=$(mktemp -d "$cfg/.credentials.XXXXXXXX")
  trap 'rm -rf -- "$tmp"' EXIT
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 825 \
    -subj /CN=wayvnc -addext "subjectAltName=IP:$ip" \
    -keyout "$tmp/tailnet-key.pem" -out "$tmp/tailnet-cert.pem" >/dev/null 2>&1
  {
    printf 'port=5900\nenable_auth=true\nusername=%s\n' "$(id -un)"
    printf 'password=%s\n' "$(/usr/bin/openssl rand -hex 12)"
    printf 'private_key_file=%s/tailnet-key.pem\ncertificate_file=%s/tailnet-cert.pem\n' "$cfg" "$cfg"
  } > "$tmp/config"
  for file in tailnet-key.pem tailnet-cert.pem config; do
    mv -n -- "$tmp/$file" "$cfg/$file"
  done
  rm -rf -- "$tmp"
  trap - EXIT
fi
[[ -f $cfg/config && ! -L $cfg/config && $(stat -c '%a' "$cfg/config") == 600 ]] || exit 1
[[ $(grep -Ec '^[[:space:]]*enable_auth[[:space:]]*=' "$cfg/config") == 1 ]] || exit 1
grep -Eq '^[[:space:]]*enable_auth[[:space:]]*=[[:space:]]*true[[:space:]]*$' "$cfg/config" || exit 1
if grep -Eq '^[[:space:]]*(relax_encryption|allow_broken_crypto)[[:space:]]*=[[:space:]]*true[[:space:]]*$' "$cfg/config"; then exit 1; fi
# Use the native Hyprland seat, not a CUA virtual seat, for cursor capture.
exec /usr/bin/wayvnc --seat=Hyprland -C "$cfg/config" "$ip" 5900
