#!/usr/bin/env bash
# Welcome Local installer: starts the app in Docker and, where this computer can,
# the small Bluetooth helper used for Wi-Fi setup. Safe to run again.
#   ./install.sh        start (or restart) and open in your browser
#   ./stop.sh           stop everything this installer started
#   ./install.sh --dry-run   show exactly what would happen, change nothing
#   ./install.sh --yes      do not ask for confirmation
# Optional environment: WELCOME_IMAGE, WELCOME_VOLUME, WELCOME_NAME,
#   WELCOME_PROVISION_SSIDS (comma-separated list restricting which Wi-Fi networks may be set up)
set -euo pipefail
cd "$(dirname -- "$0")"
yes=no; dry=no
for a in "$@"; do
  case "$a" in
    --yes|-y) yes=yes ;;
    --dry-run) dry=yes ;;
    --help|-h) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "Unknown option: $a (try --help)"; exit 2 ;;
  esac
done
image=${WELCOME_IMAGE:-ghcr.io/vpsh-code/welcome-local:preview}
volume=${WELCOME_VOLUME:-welcome-preview-data}
name=${WELCOME_NAME:-welcome-local}
state=${XDG_STATE_HOME:-$HOME/.local/state}/welcome-local
runtime=${XDG_RUNTIME_DIR:-/tmp/welcome-$(id -u)}/welcome-bluetooth
os=$(uname -s)
case "$os" in Darwin) osname=macOS ;; MINGW*|MSYS*|CYGWIN*) osname=Windows ;; *) osname=$os ;; esac
say() { printf '%s\n' "$*"; }

# Which container tool is installed (override with WELCOME_ENGINE=podman).
engine=${WELCOME_ENGINE:-$(command -v docker || command -v podman || true)}
docker() { "$engine" "$@"; }
desktop_steps() {
  say "  1. Open Docker Desktop and wait until it says it is running."
  say "  2. Open Settings, then Resources, then Network."
  say "  3. Turn on 'Enable host networking' and 'Use kernel networking for UDP'."
  say "  4. Click 'Apply & restart', then run ./install.sh again."
}
if [ "$os" != Linux ] && [ "$(basename "${engine:-none}")" != docker ]; then
  say "Welcome needs Docker Desktop on this computer ($osname)."
  [ -n "$engine" ] && say "Podman does not work for Welcome here: it cannot share this computer's network with the camera."
  say "Install it from https://www.docker.com/products/docker-desktop/ , open it once, then:"
  desktop_steps
  exit 1
fi
[ -n "$engine" ] || { say "Welcome needs Docker. Install it from https://docs.docker.com/get-docker/ , start it, then run ./install.sh again."; exit 1; }

# What this will do, shown before anything changes.
bt_possible=no
[ "$os" = Linux ] && command -v bluetoothctl >/dev/null && ls /sys/class/bluetooth 2>/dev/null | grep -q . && bt_possible=yes
say "Welcome Local installer. This is what it will do:"
say "  1. Download the Welcome app ($image) with $(basename "$engine"), if you do not have it yet."
say "  2. Create one storage space named '$volume' that keeps your camera connections."
say "  3. Start the Welcome app. It can be opened only from this computer (http://127.0.0.1:1987/)"
say "     and talks only to your cameras and your browser."
if [ "$bt_possible" = yes ]; then
  say "  4. This computer has Bluetooth, so it also starts a small background program (Python) that lets"
  say "     Welcome send your Wi-Fi details to a camera over Bluetooth. Its files are in $state."
fi
say "  $([ "$bt_possible" = yes ] && echo 5 || echo 4). Open your browser. Nothing is sent to the internet except the app download."
say "To stop: ./stop.sh. To also erase your cameras: $(basename "$engine") volume rm $volume"
if [ "$os" != Linux ]; then
  say "Before this works, Docker Desktop needs to be running with these settings:"
  desktop_steps
  say "Wi-Fi setup over Bluetooth is not available on $osname yet; add a camera with a network cable."
fi
if [ "$dry" = yes ]; then say "Dry run: nothing was changed."; exit 0; fi
if [ "$yes" != yes ] && [ -t 0 ]; then
  printf 'Continue? [Y/n] '; read -r reply
  case "$reply" in n|N|no|NO) say "Cancelled. Nothing was changed."; exit 0 ;; esac
fi
docker info >/dev/null 2>&1 || { say "$(basename "$engine") is not running. Start it, wait until it says it is running, then run ./install.sh again."; exit 1; }

mkdir -p "$state"

# 1. The app image: pulled from the registry, or loaded from a tarball next to this script.
if ! docker image inspect "$image" >/dev/null 2>&1; then
  say "Downloading the app image ..."
  docker pull "$image" >/dev/null 2>&1 || true
fi
if ! docker image inspect "$image" >/dev/null 2>&1; then
  tarball=$(ls welcome-local-image*.tar.gz 2>/dev/null | head -1 || true)
  if [ -n "$tarball" ]; then
    say "Loading $tarball ..."
    docker load -i "$tarball" >/dev/null
    docker image inspect "$image" >/dev/null 2>&1 || docker tag welcome-local:preview "$image"
  else
    say "Could not download '$image'. Check your internet connection, or put welcome-local-image*.tar.gz next to this script and run it again."
    exit 1
  fi
fi
platform=()
case "$(uname -m)" in x86_64|amd64) ;; *) platform=(--platform linux/amd64) ;; esac

# 2. Bluetooth helper: only where this computer can reach a Bluetooth radio from a script.
bluetooth=no
if [ "$os" = Linux ] && command -v bluetoothctl >/dev/null && ls /sys/class/bluetooth 2>/dev/null | grep -q .; then
  if ! python3 - "$runtime/bluetooth.sock" <<'PY' 2>/dev/null
import socket, sys
s = socket.socket(socket.AF_UNIX); s.settimeout(1); s.connect(sys.argv[1])
PY
  then
    nohup python3 helper/bluetooth-helper.py "$runtime" >"$state/helper.log" 2>&1 &
    echo $! >"$state/helper.pid"
    sleep 1
  fi
  bluetooth=yes
else
  :
fi

# 3. One-time ownership fix: a new Docker volume belongs to root, the app does not.
docker run --rm "${platform[@]}" --user 0:0 --network none --read-only --cap-drop ALL \
  --cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER --security-opt no-new-privileges:true \
  -v "$volume":/var/lib/netatmo-welcome-local "$image" prepare >/dev/null

# 4. The app.
docker rm -f "$name" >/dev/null 2>&1 || true
mounts=(-v "$volume":/var/lib/netatmo-welcome-local)
[ "$bluetooth" = yes ] && mounts+=(-v "$runtime":/run/welcome-bluetooth:ro --group-add "$(id -g)")
docker run -d --name "$name" --restart unless-stopped --network host "${platform[@]}" \
  --read-only --cap-drop ALL --security-opt no-new-privileges:true \
  --user 65532:65532 --tmpfs /tmp -e NETATMO_INSTALLATION=container \
  "${mounts[@]}" "$image" >/dev/null

for _ in $(seq 1 40); do
  docker logs "$name" 2>&1 | grep -q "Private setup session running" && break
  sleep 1
done

# 5. Make sure the page is really reachable from this computer before saying so.
if ! curl -fsS -m 3 -o /dev/null http://127.0.0.1:1987/ 2>/dev/null; then
  docker rm -f "$name" >/dev/null 2>&1 || true
  if [ "$os" != Linux ]; then
    say "Welcome could not start on $osname yet."
    say "Docker Desktop and Podman run containers inside a hidden Linux machine, so the page and the camera"
    say "connection do not reach this computer. A native $osname version is needed; it is not available yet."
    case "$(basename "$engine")" in
      docker) say "Check these Docker Desktop settings, then run ./install.sh again:"; desktop_steps
              say "If the page still does not open, Docker Desktop cannot give Welcome access to your network on this computer." ;;
    esac
  else
    say "Welcome started but its page is not reachable at http://127.0.0.1:1987/. Run: $(basename "$engine") logs $name"
  fi
  exit 1
fi

# 6. Open the browser with this computer's private link (never printed).
link=$(docker exec "$name" /opt/netatmo-welcome-local/netatmo-local --data-dir /var/lib/netatmo-welcome-local gui-link 2>/dev/null || true)
[ -n "$link" ] || link="http://127.0.0.1:1987/"
case "$os" in
  Darwin) open "$link" >/dev/null 2>&1 || say "Open http://127.0.0.1:1987/ in your browser." ;;
  MINGW*|MSYS*|CYGWIN*) cmd.exe /c start "" "$link" >/dev/null 2>&1 || say "Open http://127.0.0.1:1987/ in your browser." ;;
  *) xdg-open "$link" >/dev/null 2>&1 || say "Open http://127.0.0.1:1987/ in your browser." ;;
esac
say "Welcome is running. Run ./stop.sh to stop it."
