#!/usr/bin/env bash
# Welcome Local installer: starts the app in Docker and, where this computer can,
# the small Bluetooth helper used for Wi-Fi setup. Safe to run again.
#   ./install.sh        start (or restart) and open in your browser
#   ./stop.sh           stop everything this installer started
# Optional environment: WELCOME_IMAGE, WELCOME_VOLUME, WELCOME_NAME,
#   WELCOME_PROVISION_SSIDS (comma-separated list restricting which Wi-Fi networks may be set up)
set -euo pipefail
cd "$(dirname -- "$0")"
image=${WELCOME_IMAGE:-ghcr.io/vpsh-code/welcome-local:preview}
volume=${WELCOME_VOLUME:-welcome-preview-data}
name=${WELCOME_NAME:-welcome-local}
state=${XDG_STATE_HOME:-$HOME/.local/state}/welcome-local
runtime=${XDG_RUNTIME_DIR:-/tmp/welcome-$(id -u)}/welcome-bluetooth
os=$(uname -s)
say() { printf '%s\n' "$*"; }
mkdir -p "$state"

# Docker or Podman, whichever is installed (override with WELCOME_ENGINE=podman).
engine=${WELCOME_ENGINE:-$(command -v docker || command -v podman || true)}
[ -n "$engine" ] || { say "Docker or Podman is required: https://docs.docker.com/get-docker/ or https://podman.io/"; exit 1; }
docker() { "$engine" "$@"; }
docker info >/dev/null 2>&1 || { say "$(basename "$engine") is not running. Start it (for Podman: 'podman machine start'), then run ./install.sh again."; exit 1; }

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
  say "Wi-Fi setup over Bluetooth is not available on this computer yet: use a network cable to add a camera."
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
    say "Welcome could not start on $os yet."
    say "Docker Desktop and Podman run containers inside a hidden Linux machine, so the page and the camera"
    say "connection do not reach this computer. A native $os version is needed; it is not available yet."
    case "$(basename "$engine")" in
      docker) say "You can try Docker Desktop 4.34 or newer: Settings > Resources > Network > Enable host networking, restart Docker, run ./install.sh again." ;;
      podman) say "Podman has no setting that fixes this." ;;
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
