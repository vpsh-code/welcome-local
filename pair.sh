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
#   ./pair.sh --apple NAME          add camera NAME to the Apple Home app: shows the QR code to scan with the iPhone
#                                   (Linux/Docker; asks before it opens the pairing port on your network)
#   ./pair.sh --apple all           the same for every camera in Welcome: one restart, one QR code per camera
#   ./pair.sh --yes                 skip the "are you sure?" questions (never the PIN)
# Environment: WELCOME_NAME (container name; found automatically), BRIDGE_IP (the Docker address Frigate
#   uses to reach Welcome; found automatically), WELCOME_NATIVE_BIN (Mac: the program's path)
set -euo pipefail
force=""; cam=""; ip=""; mode=pair; wifi=no; imp=""; from=""; stream=""; rel=""; yes=""; ap=""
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
    --apple) mode=apple; ap=${2:?--apple needs a camera name}; shift 2 ;;
    --force) force=--force; shift ;;
    --yes|-y) yes=--yes; shift ;;
    --no-restart) shift ;;   # kept so older instructions still work; the app restarts itself
    --update) shift; exec "$(dirname -- "$0")/update.sh" "$@" ;;
    --help|-h) sed -n '2,/^set -/{/^set -/!p}' "$0"; exit 0 ;;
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
    # The main app is the Compose service "local"; the Apple service uses the same image.
    found=$("$engine" ps --filter label=com.docker.compose.service=local --format '{{.Names}} {{.Image}}' | awk '$2 ~ /welcome-local/ {print $1}')
    [ -n "$found" ] || found=$("$engine" ps --format '{{.Names}} {{.Image}}' | awk '$2 ~ /welcome-local/ && $2 !~ /socat/ && $1 !~ /-apple(-[0-9]+)?$/ {print $1}')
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
  apple)
    [ "$piped" = yes ] || { echo "Apple Home from the terminal needs the Docker install (Linux) for now."; exit 1; }
    dir=$(cd "$(dirname -- "$0")" && pwd)
    aport=${APPLE_PORT:-1986}
    comp() { (cd "$dir" && "$engine" compose --profile apple "$@"); }
    # Which cameras: one name, or "all" (every camera in Welcome).
    if [ "$ap" = all ]; then
      names=$(tty=-i; nl status 2>/dev/null | awk -F' [|] ' 'NF>1 {print $1}')
      [ -n "$names" ] || { echo "No cameras in Welcome yet. Add one first: ./pair.sh"; exit 1; }
    else names=$ap; fi
    # 1. Each accessory (made once) and its setup code. The code is computed from the saved setup,
    #    so no service has to be running, and it is never written to a log.
    shown=(); codes=(); skipped=(); stopped=no
    for n in $names; do
      try_qr() { out=$(tty=-i; nl apple-home-qr "$n" 2>&1); }
      if ! try_qr; then
        case "$out" in
          *"Already added"*) [ "$ap" = all ] && { skipped+=("$n"); continue; }; echo "$out"; exit 1 ;;
          # Older app images asked a running service for the code; this script needs the newer program.
          *"local API"*|*"go2rtc API"*) echo "This Welcome app is older than these scripts and cannot show the Apple Home code yet."; echo "Update the app (./update.sh) once a newer image is published, then run this again. Nothing was changed."; exit 1 ;;
        esac
        first=$out
        # Adding a camera edits the Apple service's file: stop the service first (it is started again below).
        if [ "$stopped" = no ]; then [ -z "$(comp ps -q apple 2>/dev/null)" ] || comp stop apple >/dev/null 2>&1 || true; stopped=yes; fi
        if ! made=$(tty=-i; nl apple-home-enable "$n" 2>&1); then echo "$first"; echo "$made"; exit 1; fi
        try_qr || { echo "$out"; exit 1; }
      fi
      shown+=("$n"); codes+=("$out")
    done
    for n in ${skipped[@]+"${skipped[@]}"}; do echo "'$n' is already added to a Home; skipped."; done
    [ ${#shown[@]} -gt 0 ] || { echo "Nothing to add."; exit 0; }
    # 2. The Apple service (a second container) must answer the iPhone on the network.
    if [ -z "$(comp ps -q apple 2>/dev/null)" ] && command -v ss >/dev/null && ss -ltn "sport = :$aport" | grep -q LISTEN; then
      echo "Port $aport is already used by another program (maybe an older Apple Home service). See: ss -ltnp | grep :$aport"
      echo "Stop that one, or free the port, then run this again. Nothing was changed on your network."
      exit 1
    fi
    if [ -z "$yes" ]; then
      echo "To let the iPhone add ${shown[*]}, Welcome opens its pairing port ($aport) on your home network."
      echo "It answers only the pairing steps of Apple Home; everything else on that port is refused."
      read -r -p "Continue? [y/N] " a; [ "$a" = y ] || [ "$a" = Y ] || { echo "Nothing changed."; exit 0; }
    fi
    nl apple-home-publish
    comp up -d apple >/dev/null
    comp restart apple >/dev/null
    # 3. Prove from this computer's network address that only pairing is reachable. Otherwise stop.
    lan=$(hostname -I 2>/dev/null | awk '{print $1}')
    if command -v curl >/dev/null && [ -n "$lan" ]; then
      sleep 3
      code=$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://$lan:$aport/api/config" || true)
      case "$code" in
        404) ;;
        000) echo "The Apple service did not answer on $lan:$aport. Look at: $engine ps -a | grep apple   and   $engine logs --tail 30 <that container>"; exit 1 ;;
        *) comp stop apple >/dev/null; echo "The Apple service answered ($code) to more than pairing. It was stopped. Nothing is exposed."; exit 1 ;;
      esac
    else
      echo "(Could not check from the network side: curl or the address is missing. Check that http://<this-computer>:$aport/api/config returns 404.)"
    fi
    i=0
    for n in "${shown[@]}"; do
      echo; [ ${#shown[@]} -gt 1 ] && echo "=== $n ($((i+1)) of ${#shown[@]}) ==="
      printf '%s\n' "${codes[$i]}"; i=$((i+1))
    done
    echo
    echo "On the iPhone: Home app > + > Add Accessory > scan a code above (or Enter Code Manually). Add the cameras one at a time."
    echo "The iPhone and this computer must be on the same network. After a camera is added its code is no longer valid."
    echo "Keep the codes private: anyone with one can add that camera to their Home until you add it." ;;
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
