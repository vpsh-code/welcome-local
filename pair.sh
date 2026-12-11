#!/usr/bin/env bash
# Everything the page does, from a terminal: Linux, Mac, and over SSH. Thin wrapper around
# `netatmo-local app ...` (which talks to the running app with its private session, so it gets the
# same safety checks as the page) and `netatmo-local wifi-setup` (Wi-Fi over Bluetooth).
# The PIN and the Wi-Fi password are typed here (hidden) and are never logged or put on a command line.
#   ./pair.sh                       find an unpaired camera, ask its name and PIN, check real video
#   ./pair.sh --wifi                first set up the camera's Wi-Fi over Bluetooth (needs a Bluetooth
#                                   adapter on this computer), then pair
#   ./pair.sh --name door           name for the camera (letters, digits, underscore)
#   ./pair.sh --ip 192.168.1.50     use this camera address
#   ./pair.sh --list                the cameras in Welcome and the cameras on the network
#   ./pair.sh --show                the Frigate lines for the cameras in Welcome
#   ./pair.sh --import NAME --from FILE [--stream KEY] [--ip ADDRESS]
#                                   take over a camera that is ALREADY paired (for example by go2rtc),
#                                   using the keys in FILE. No PIN, no reset. The old setup keeps working.
#   ./pair.sh --release NAME        ask the camera to forget this Welcome (authenticated unpairing; keys
#                                   are backed up first). It can then be paired again.
#   ./pair.sh --release NAME --force   remove the entry without asking the camera (it was reset, is off or gone)
#   ./pair.sh --update              update Welcome and these scripts to the newest version (same as ./update.sh)
#   ./pair.sh --yes                 skip the "are you sure?" questions (never the PIN)
# Environment: WELCOME_NAME (container name; found automatically), BRIDGE_IP (the Docker address Frigate
#   uses to reach Welcome; found automatically), WELCOME_NATIVE_BIN (Mac: the program's path)
set -euo pipefail
force=""; cam=""; ip=""; mode=pair; wifi=no; imp=""; from=""; stream=""; rel=""; yes=""
while [ $# -gt 0 ]; do
  case "$1" in
    --name) cam=${2:?--name needs a name}; shift 2 ;;
    --ip) ip=${2:?--ip needs an address}; shift 2 ;;
    --wifi) wifi=yes; shift ;;
    --list) mode=list; shift ;;
    --show) mode=show; shift ;;
    --import) mode=import; imp=${2:?--import needs a camera name}; shift 2 ;;
    --from) from=${2:?--from needs a file}; shift 2 ;;
    --stream) stream=${2:?--stream needs a key}; shift 2 ;;
    --release) mode=release; rel=${2:?--release needs a camera name}; shift 2 ;;
    --force) force=--force; shift ;;
    --yes|-y) yes=--yes; shift ;;
    --no-restart) shift ;;   # kept so older instructions still work; the app restarts itself
    --update) shift; exec "$(dirname -- "$0")/update.sh" "$@" ;;
    --help|-h) sed -n '2,21p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (try --help)"; exit 2 ;;
  esac
done

tty=-i; [ -t 0 ] && tty=-it
frigate=()
if [ "$(uname -s)" = Darwin ]; then
  bin=${WELCOME_NATIVE_BIN:-$HOME/.welcome-local/current/bin/netatmo-local}
  [ -x "$bin" ] || { echo "Welcome is not installed on this Mac. Run ./install.sh first."; exit 1; }
  nl() { "$bin" "$@"; }
  piped=no
else
  engine=${WELCOME_ENGINE:-$(command -v docker || command -v podman || true)}
  [ -n "$engine" ] || { echo "Docker was not found."; exit 1; }
  c=${WELCOME_NAME:-}
  if [ -z "$c" ] && "$engine" ps --format '{{.Names}}' | grep -qx welcome-local; then c=welcome-local; fi
  if [ -z "$c" ]; then
    found=$("$engine" ps --format '{{.Names}} {{.Image}}' | awk '$2 ~ /welcome-local/ && $2 !~ /socat/ {print $1}')
    [ "$(printf '%s\n' "$found" | grep -c .)" = 1 ] || { echo "Could not tell which container is Welcome. Set WELCOME_NAME=<container name>. Running: $("$engine" ps --format '{{.Names}}' | tr '\n' ' ')"; exit 1; }
    c=$found
  fi
  nl() { "$engine" exec $tty "$c" /opt/netatmo-welcome-local/netatmo-local "$@"; }
  piped=yes
  # Frigate as a container on this machine reaches Welcome through the Docker bridge forwarder.
  bridge=${BRIDGE_IP:-}
  if [ -z "$bridge" ] && [ -f .env ]; then bridge=$(sed -n 's/^BRIDGE_IP=//p' .env | head -1); fi
  if [ -z "$bridge" ]; then
    fr=$("$engine" ps --format '{{.Names}}' | grep -i -m1 frigate || true)
    [ -n "$fr" ] && bridge=$("$engine" inspect "$fr" -f '{{range .NetworkSettings.Networks}}{{.Gateway}} {{end}}' | awk '{print $1}')
  fi
  [ -n "$bridge" ] && frigate=(--host "$bridge" --port "${FRIGATE_PORT:-18554}")
fi

case "$mode" in
  list) nl app list ;;
  show) nl app show ${frigate[@]+"${frigate[@]}"} ;;
  release) nl app release "$rel" $force $yes ;;
  import)
    [ -n "$from" ] && [ -r "$from" ] || { echo "Give a readable go2rtc file: --from /path/to/file.yaml"; exit 2; }
    args=(app import "$imp" ${stream:+--stream "$stream"} ${ip:+--ip "$ip"} ${frigate[@]+"${frigate[@]}"})
    if [ "$piped" = yes ]; then
      # A container cannot read host files: confirm here, then pass the file on standard input.
      echo "The pairing keys in $from will be used for '$imp'. The old setup keeps working; nothing is deleted."
      if [ -z "$yes" ]; then read -r -p "Use this existing pairing? [y/N] " a; [ "$a" = y ] || [ "$a" = Y ] || { echo "Nothing changed."; exit 0; }; fi
      "$engine" exec -i "$c" /opt/netatmo-welcome-local/netatmo-local "${args[@]}" --from - --yes < "$from"
    else
      nl "${args[@]}" --from "$from" $yes
    fi ;;
  pair)
    [ -t 0 ] || { echo "Run this in a terminal: you type the PIN (and the Wi-Fi password with --wifi) here."; exit 1; }
    wait=()
    if [ "$wifi" = yes ]; then
      nl wifi-setup
      echo "Waiting for the camera to appear on your network (up to 90 seconds)..."
      wait=(--wait 90)
    fi
    nl app pair ${cam:+--name "$cam"} ${ip:+--ip "$ip"} $yes ${wait[@]+"${wait[@]}"} ${frigate[@]+"${frigate[@]}"} ;;
esac
