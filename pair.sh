#!/usr/bin/env bash
# Pair a camera from the terminal (for servers and other headless machines), then print the
# lines to paste into Frigate. The PIN is typed here and is never shown, logged or put in a
# command line.
#   ./pair.sh                       find the camera, ask its name, ask for the PIN
#   ./pair.sh --ip 192.168.1.50     use this camera address (skip the search)
#   ./pair.sh --name entrance       name for the camera (letters, digits, underscore)
#   ./pair.sh --wifi                first set up the camera's Wi-Fi over Bluetooth (needs a Bluetooth adapter
#                                   on this computer and the helper that ./install.sh starts), then pair.
#                                   On a Mac it does the Wi-Fi step only; finish in the Welcome app.
#   ./pair.sh --no-restart          do not restart Welcome afterwards
#   ./pair.sh --show                print the Frigate lines for cameras already paired (no pairing)
#   ./pair.sh --import NAME --from FILE [--stream KEY] [--ip ADDRESS]
#                                   take over a camera that is ALREADY paired (for example by go2rtc),
#                                   using the keys in FILE. No PIN, no reset. The old setup keeps working.
#   ./pair.sh --release NAME        ask the camera to forget this Welcome (authenticated unpairing; keys
#                                   are backed up first). The camera can then be paired again with ./pair.sh
# Environment: WELCOME_NAME (container name; found automatically if only one),
#   BRIDGE_IP (Docker bridge address Frigate uses; found automatically)
set -euo pipefail
ip=""; cam=""; restart=yes; show=no; wifi=no; imp=""; from=""; stream=""; rel=""
while [ $# -gt 0 ]; do
  case "$1" in
    --ip) ip=${2:?--ip needs an address}; shift 2 ;;
    --name) cam=${2:?--name needs a name}; shift 2 ;;
    --no-restart) restart=no; shift ;;
    --show) show=yes; shift ;;
    --wifi) wifi=yes; shift ;;
    --import) imp=${2:?--import needs a camera name}; shift 2 ;;
    --from) from=${2:?--from needs a file}; shift 2 ;;
    --stream) stream=${2:?--stream needs a key}; shift 2 ;;
    --release) rel=${2:?--release needs a camera name}; shift 2 ;;
    --help|-h) sed -n '2,18p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (try --help)"; exit 2 ;;
  esac
done
if [ "$wifi" = yes ] && [ "$(uname -s)" = Darwin ]; then
  bin=${WELCOME_NATIVE_BIN:-$HOME/.welcome-local/current/bin/netatmo-local}
  [ -x "$bin" ] || { echo "Welcome is not installed on this Mac. Run ./install.sh first."; exit 1; }
  [ -t 0 ] || { echo "Run this in a terminal: you type the Wi-Fi password here."; exit 1; }
  "$bin" wifi-setup
  echo "Now open Welcome (Applications) to finish pairing: it asks for the camera's PIN."
  exit 0
fi
engine=${WELCOME_ENGINE:-$(command -v docker || command -v podman || true)}
[ -n "$engine" ] || { echo "Docker was not found. On a Mac use the Welcome app instead."; exit 1; }

c=${WELCOME_NAME:-}
if [ -z "$c" ] && "$engine" ps --format '{{.Names}}' | grep -qx welcome-local; then
  c=welcome-local   # the name ./install.sh uses
fi
if [ -z "$c" ]; then
  found=$("$engine" ps --format '{{.Names}} {{.Image}}' | awk '$2 ~ /welcome-local/ && $2 !~ /socat/ {print $1}')
  [ "$(printf '%s\n' "$found" | grep -c .)" = 1 ] || { echo "Could not tell which container is Welcome. Set WELCOME_NAME=<container name>. Running: $("$engine" ps --format '{{.Names}}' | tr '\n' ' ')"; exit 1; }
  c=$found
fi
nl=(/opt/netatmo-welcome-local/netatmo-local)
run() { "$engine" exec "$@"; }

find_bridge() {
  bridge=${BRIDGE_IP:-}
  if [ -z "$bridge" ] && [ -f .env ]; then bridge=$(sed -n 's/^BRIDGE_IP=//p' .env | head -1); fi
  if [ -z "$bridge" ]; then
    fr=$("$engine" ps --format '{{.Names}}' | grep -i -m1 frigate || true)
    [ -n "$fr" ] && bridge=$("$engine" inspect "$fr" -f '{{range .NetworkSettings.Networks}}{{.Gateway}} {{end}}' | awk '{print $1}')
  fi
  bridge=${bridge:-172.17.0.1}
}
frigate_lines() {
  find_bridge
  for cam in "$@"; do
cat <<EOF

  go2rtc:
    streams:
      $cam: rtsp://$bridge:18554/${cam}_enhanced
  cameras:
    $cam:
      ffmpeg:
        inputs:
          - path: rtsp://127.0.0.1:8554/$cam
            input_args: preset-rtsp-restream
            roles: [detect, record]
EOF
  done
  echo
  echo "$bridge is the address Frigate (a container on this machine) uses to reach Welcome; it needs"
  echo "the forwarder: docker compose -f compose.yaml -f compose.frigate.yaml up -d"
}
paired_names() { run "$c" "${nl[@]}" status 2>/dev/null | awk -F' *\\| *' 'NF>1{print $1}'; }
if [ "$show" = yes ]; then
  cams=$(paired_names)
  [ -n "$cams" ] || { echo "No cameras are paired yet. Run ./pair.sh to pair one."; exit 0; }
  echo "Paired cameras: $(echo $cams | tr '\n' ' ')"
  echo "Add this to Frigate's config.yml, then restart Frigate:"
  # shellcheck disable=SC2086
  frigate_lines $cams
  exit 0
fi

# --- Talks to Welcome's own local API (the same one the page uses). The private session token is
# read here, kept in a 0600 temp file for the call, and never printed or put on a command line.
api() {  # api PATH JSONFILE  -> prints the JSON reply
  command -v curl >/dev/null && command -v python3 >/dev/null || { echo "This needs curl and python3 on this machine."; exit 1; }
  local link origin tok hdr
  link=$(run "$c" "${nl[@]}" gui-link 2>/dev/null) || { echo "Welcome is not ready. Check: docker logs $c"; exit 1; }
  origin=${link%%/#*}; tok=${link##*/#}
  hdr=$(mktemp); chmod 600 "$hdr"
  printf 'X-Netatmo-Session: %s\nOrigin: %s\nContent-Type: application/json\n' "$tok" "$origin" > "$hdr"
  curl -s -m 120 -H @"$hdr" --data-binary @"$2" "$origin$1" || true
  rm -f "$hdr"
}
reply() {  # prints the error text, or nothing on success; returns 1 on error
  python3 -c 'import sys,json
try: d=json.load(sys.stdin)
except Exception: print("No answer from Welcome."); sys.exit(1)
e=d.get("error") if isinstance(d,dict) else None
if e: print(e); sys.exit(1)'
}
wait_engine() {
  for _ in $(seq 1 30); do run "$c" "${nl[@]}" doctor >/dev/null 2>&1 && return 0; sleep 1; done; return 1
}

if [ -n "$rel" ]; then
  echo "This tells the camera '$rel' to forget this Welcome. The camera confirms, the keys are backed up"
  echo "privately first, and the camera can then be paired again (here or anywhere) without a factory reset."
  echo "Anything using '$rel' from Welcome (Frigate) stops getting video."
  read -r -p "Release '$rel'? [y/N] " yn; [ "$yn" = y ] || [ "$yn" = Y ] || { echo "Nothing changed."; exit 0; }
  tmp=$(mktemp); chmod 600 "$tmp"; printf '{"name":"%s"}' "$rel" > "$tmp"
  out=$(api /api/remove "$tmp" | reply) && r=0 || r=$?; rm -f "$tmp"
  if [ "$r" != 0 ]; then echo "Not released: $out"; echo "Nothing was forgotten. If the camera is off or was reset, the page's 'remove anyway' option can clean up."; exit 1; fi
  echo "Released. '$rel' is unpaired and available. Pair it again with: ./pair.sh --name $rel"
  exit 0
fi

if [ -n "$imp" ]; then
  [ -n "$from" ] || { echo "Give the go2rtc file that holds the pairing: --from /path/to/file.yaml"; exit 2; }
  [ -r "$from" ] || { echo "Cannot read $from (check the path and that you are root)."; exit 2; }
  case "$imp" in ""|*[!a-z0-9_]*) echo "Use lower-case letters, digits and underscore only."; exit 2 ;; esac
  stream=${stream:-${imp}_local}
  url=$(python3 - "$from" "$stream" <<'PY'
import re,sys
t=open(sys.argv[1]).read()
m=re.search(r"^[ \t]*"+re.escape(sys.argv[2])+r":\s*['\"]?(homekit://[^'\"\s]+)",t,re.M)
print(m.group(1) if m else "")
PY
)
  [ -n "$url" ] || { echo "No homekit source named '$stream' in $from. Use --stream KEY to name it."; exit 1; }
  if [ -z "$ip" ]; then
    ip=$(python3 -c 'import sys,urllib.parse as u;print(u.urlparse(sys.argv[1]).hostname or "")' "$url")
  fi
  have=$(run "$c" "${nl[@]}" discover 2>&1 | grep -F "| paired" || true)
  if ! printf '%s\n' "$have" | grep -qF "| $ip |"; then
    echo "Welcome does not see a paired camera at $ip (it saw: ${have:-none})."
    echo "The camera must be reachable and announced on this network (mDNS). Give its current address with --ip."
    exit 1
  fi
  echo "Found a paired camera at $ip. The keys in $from will be used for '$imp'."
  echo "The old setup keeps working; both can use the camera. Nothing is deleted."
  read -r -p "Use this existing pairing? [y/N] " yn; [ "$yn" = y ] || [ "$yn" = Y ] || { echo "Nothing changed."; exit 0; }
  tmp=$(mktemp); chmod 600 "$tmp"
  python3 - "$imp" "$ip" "$url" > "$tmp" <<'PY'
import json,sys
print(json.dumps({"name":sys.argv[1],"ip":sys.argv[2],"url":sys.argv[3],"confirmed":True}))
PY
  out=$(api /api/import-homekit "$tmp" | reply) && r=0 || r=$?; rm -f "$tmp"
  [ "$r" = 0 ] || { echo "Not imported: $out"; exit 1; }
  echo "Imported. Restarting Welcome..."; "$engine" restart "$c" >/dev/null
  if wait_engine; then echo "The engine is running."; else echo "The engine did not start within 30 s. Check: docker logs $c"; exit 1; fi
  echo; echo "Add this to Frigate's config.yml, then restart Frigate:"
  frigate_lines "$imp"; echo "Check Frigate's Live view shows the picture before you remove any older source."
  exit 0
fi

if [ "$wifi" = yes ]; then
  [ -t 0 ] || { echo "Run this in a terminal: you type the Wi-Fi password and PIN here."; exit 1; }
  # The Wi-Fi step is the program's own `wifi-setup` command (same code on Linux and Mac).
  "$engine" exec -it "$c" "${nl[@]}" wifi-setup || exit $?
  echo "Waiting for the camera to appear on your network (up to 90 seconds)..."
  attempts=30
else
  attempts=1
fi

if [ -z "$ip" ]; then
  echo "Looking for cameras (a few seconds)..."
  list=""
  for _ in $(seq 1 "$attempts"); do
    list=$(run "$c" "${nl[@]}" discover 2>&1 | grep -F "| available" || true)
    [ -n "$list" ] && break
    [ "$attempts" -gt 1 ] && sleep 3
  done
  [ -n "$list" ] || { have=$(paired_names | tr '\n' ' '); [ -z "$have" ] || echo "Already paired here: $have  (run ./pair.sh --show for their Frigate lines)"; echo "No unpaired camera found. It must be powered, on this network and not paired to anything else. (Cameras that are already paired are not listed.)"; exit 1; }
  n=$(printf '%s\n' "$list" | grep -c .)
  if [ "$n" = 1 ]; then pick=$list; else
    printf '%s\n' "$list" | nl -w2 -s'  '
    read -r -p "Which one? " i; pick=$(printf '%s\n' "$list" | sed -n "${i}p")
  fi
  ip=$(printf '%s' "$pick" | awk -F' *\\| *' '{print $2}')
  echo "Found: $pick"
fi
case "$ip" in *[!0-9.]*|"") echo "That does not look like an IPv4 address: $ip"; exit 2 ;; esac
if command -v ip >/dev/null 2>&1 && ! ip -4 -o addr 2>/dev/null | awk '{print $4}' | grep -q "^${ip%.*}\."; then
  echo "Note: this computer has no address in the camera's network (${ip%.*}.x). Video needs router rules between them: see the README, 'Camera on another network'."
fi

if [ -z "$cam" ]; then read -r -p "Name for this camera (for example entrance): " cam; fi
case "$cam" in ""|*[!a-z0-9_]*) echo "Use lower-case letters, digits and underscore only."; exit 2 ;; esac

[ -t 0 ] || { echo "Run this in a terminal: the PIN is typed here."; exit 1; }
echo "Pairing $cam at $ip. Type the 8-digit PIN from the camera's label when asked."
run -it "$c" "${nl[@]}" pair --name "$cam" --ip "$ip"

[ "$restart" = no ] || { echo "Restarting Welcome..."; "$engine" restart "$c" >/dev/null; }
echo "Checking the engine..."
ok=no
for _ in $(seq 1 30); do
  if run "$c" "${nl[@]}" doctor >/dev/null 2>&1; then ok=yes; break; fi
  sleep 1
done
if [ "$ok" = yes ]; then echo "The engine is running."; else echo "The engine did not start within 30 s. Check: docker logs $c   (do not pair again; the camera is already paired)"; fi

echo
echo "Paired. Add this to Frigate's config.yml, then restart Frigate:"
# shellcheck disable=SC2086
frigate_lines "$cam"
echo "Check Frigate's Live view shows the picture before you remove any older source."
