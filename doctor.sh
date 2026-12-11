#!/usr/bin/env bash
# Welcome Local: find out what is happening. Safe to paste into a bug report:
# it prints the addresses of your cameras on your own network, and no keys, PINs or Wi-Fi passwords.
#   ./doctor.sh            run every check
#   ./doctor.sh log        only the app's recent log
#   ./doctor.sh network    only: does this computer see the cameras?
#   ./doctor.sh app        only: what did the app itself find?
#   ./doctor.sh bluetooth  only: what the Bluetooth setup helper saw (Mac)
#   ./doctor.sh blocker    only: can this computer reach the cameras?
set -uo pipefail
os=$(uname -s)
name=${WELCOME_NAME:-welcome-local}
engine=${WELCOME_ENGINE:-$(command -v docker || command -v podman || true)}
bin=$HOME/.welcome-local/current/bin
data=$HOME/.local/share/welcome-local-native
want=${1:-all}
say() { printf '%s\n' "$*"; }
head_() { say ""; say "== $* =="; }
native_mac() { [ "$os" = Darwin ] && [ -x "$bin/netatmo-local" ]; }

# Run a command for N seconds, then stop it and print what it said (portable: macOS has no `timeout`).
run_for() {
  local secs=$1; shift
  local out; out=$(mktemp)
  "$@" >"$out" 2>/dev/null &
  local pid=$!
  sleep "$secs"
  kill "$pid" >/dev/null 2>&1; wait "$pid" 2>/dev/null
  cat "$out"; rm -f "$out"
}

# Cameras this computer can see through the system's own discovery: lines of "name|ip|port".
see_cameras() {
  if [ "$os" = Darwin ]; then
    local names n out host port ip
    names=$(run_for 4 /usr/bin/dns-sd -B _hap._tcp local. | awk '/ Add /{ sub(/.*_hap\._tcp\. +/, ""); print }' | sort -u | grep -i netatmo || true)
    while IFS= read -r n; do
      [ -n "$n" ] || continue
      out=$(run_for 3 /usr/bin/dns-sd -L "$n" _hap._tcp local.)
      host=$(printf '%s\n' "$out" | sed -n 's/.*can be reached at \(.*\):\([0-9]*\) (interface.*/\1/p' | head -1)
      port=$(printf '%s\n' "$out" | sed -n 's/.*can be reached at \(.*\):\([0-9]*\) (interface.*/\2/p' | head -1)
      ip=$(run_for 2 /usr/bin/dns-sd -G v4 "$host" | awk '/ Add /{for(i=1;i<=NF;i++) if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/){print $i; exit}}')
      printf '%s|%s|%s\n' "$n" "${ip:-?}" "${port:-?}"
    done <<<"$names"
  elif command -v avahi-browse >/dev/null; then
    avahi-browse -rtp _hap._tcp 2>/dev/null | awk -F';' '$1=="=" && $3=="IPv4" && tolower($4) ~ /netatmo/ {print $4"|"$8"|"$9}' | sort -u
  fi
}

check_log() {
  head_ "1. The app's recent log"
  if [ "$os" = Darwin ]; then
    f=$HOME/Library/Logs/welcome-local.log
    if [ -f "$f" ]; then tail -n 25 "$f"; else say "No log yet ($f). Is Welcome installed? Run ./install.sh"; fi
    if launchctl print "gui/$(id -u)/local.welcome.app" >/dev/null 2>&1; then say "(background service: running)"; else say "(background service: NOT running. Open Welcome from Applications, or run ./install.sh)"; fi
  elif [ -n "$engine" ]; then
    "$engine" ps -a --filter "name=$name" --format '{{.Names}}: {{.Status}}' 2>/dev/null
    "$engine" logs --tail 25 "$name" 2>&1 | sed 's/\(client_private\|device_public\)=[0-9a-f]*/\1=***/g'
  fi
  if curl -fsS -m 3 -o /dev/null http://127.0.0.1:1987/ 2>/dev/null; then say "(the page answers at http://127.0.0.1:1987/)"; else say "(the page does NOT answer at http://127.0.0.1:1987/)"; fi
}

check_network() {
  head_ "2. Does this computer see the cameras on the network?"
  cams=$(see_cameras)
  if [ -z "$cams" ]; then
    say "No Netatmo camera is announcing itself to this computer."
    say "  - Is the camera powered and its light on, with the cable or Wi-Fi connected? Wait a minute after power-up."
    say "  - Is this computer on the same network as the camera, or does your router pass discovery (mDNS) between them?"
  else
    say "Seen on the network (name | address | port):"; printf '%s\n' "$cams" | sed 's/^/  /'
  fi
}

check_app() {
  head_ "3. What does the app itself see right now?"
  link=""
  if native_mac; then
    link=$("$bin/netatmo-local" gui-link 2>/dev/null)
  elif [ -n "$engine" ] && "$engine" ps --format '{{.Names}}' 2>/dev/null | grep -qx "$name"; then
    link=$("$engine" exec "$name" /opt/netatmo-welcome-local/netatmo-local gui-link 2>/dev/null)
  fi
  if [ -z "$link" ]; then say "The app is not running, so it found nothing. Run ./install.sh"; return; fi
  # The private key stays inside this script and is never printed.
  found=$(curl -fsS -m 40 -H "X-Netatmo-Session: ${link#*#}" -H 'Content-Type: application/json' \
    -H 'Origin: http://127.0.0.1:1987' -d '{}' http://127.0.0.1:1987/api/discover 2>&1)
  link=""
  if [ -z "$found" ]; then say "The app did not answer. See check 1."; return; fi
  case "$found" in *'"cameras"'*) ;; *) say "The app answered with an error: $(printf '%s' "$found" | cut -c1-200)"; return ;; esac
  n=$(printf '%s' "$found" | grep -o '"pairingStatus"' | wc -l | tr -d ' ')
  say "The app sees $n camera(s):"
  printf '%s' "$found" | awk '{gsub(/\},\{/,"}\n{"); print}' | while IFS= read -r o; do
    nm=$(printf '%s' "$o" | sed -n 's/.*"name":"\([^"]*\)".*/\1/p')
    [ -n "$nm" ] || continue
    ip=$(printf '%s' "$o" | sed -n 's/.*"ip":"\([^"]*\)".*/\1/p')
    st=$(printf '%s' "$o" | sed -n 's/.*"pairingStatus":"\([^"]*\)".*/\1/p')
    cf=$(printf '%s' "$o" | sed -n 's/.*"configured":"\([^"]*\)".*/\1/p')
    say "  $nm | $ip | $st${cf:+ | set up here as '$cf'}"
  done
  say "(pairingStatus: ready = can be added, paired = already set up, unknown = could not tell)"
}

check_bluetooth() {
  say "== Bluetooth helper =="
  l=$HOME/Library/Logs/welcome-bluetooth.log
  if [ ! -f "$l" ]; then say "No Bluetooth log yet. It is only used on a Mac, when you choose Wi-Fi setup."; return; fi
  say "Last lines (devices the Mac saw while looking for the camera):"
  tail -n 25 "$l"
}
check_blocker() {
  head_ "4. Can this computer reach the cameras?"
  if [ "$os" = Darwin ] && [ -x /usr/libexec/ApplicationFirewall/socketfilterfw ]; then
    fw=$(/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate 2>/dev/null || true)
    case "$fw" in
      *"enabled"*|*"State = 1"*|*"State = 2"*)
        say "  The macOS firewall is on. If video stays red although the camera is reachable, open System Settings > Network > Firewall > Options"
        say "  and allow incoming connections for Welcome (the camera sends video to this Mac on UDP 8443)." ;;
      *) say "  The macOS firewall is off, so it is not blocking video." ;;
    esac
  fi
  cams=${cams:-$(see_cameras)}
  [ -n "$cams" ] || { say "No camera seen, so nothing to test. See check 2."; return; }
  while IFS='|' read -r n ip port; do
    [ "$ip" != "?" ] && [ -n "$ip" ] || { say "  $n: address unknown"; continue; }
    if nc -z -w 3 "$ip" "${port:-5001}" >/dev/null 2>&1; then
      say "  $n ($ip): reachable"
    else
      say "  $n ($ip): NOT reachable on port ${port:-5001}"
      mine=$(ipconfig getifaddr en0 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}')
      if [ -n "${mine:-}" ] && [ "${mine%.*}" != "${ip%.*}" ]; then
        say "     This computer ($mine) and the camera are on different networks: your router or firewall must allow"
        say "     this computer -> camera TCP ${port:-5001}, and camera -> this computer UDP 8443."
      fi
      [ "$os" = Darwin ] && say "     On a Mac also check System Settings > Privacy & Security > Local Network: Terminal and Welcome must be on."
    fi
  done <<<"$cams"
}

case "$want" in
  all) check_log; check_network; check_app; check_bluetooth; check_blocker ;;
  log) check_log ;; network) check_network ;; app) check_app ;; bluetooth) check_bluetooth ;; blocker) check_blocker ;;
  *) say "Usage: ./doctor.sh [log|network|app|bluetooth|blocker]"; exit 2 ;;
esac
say ""
