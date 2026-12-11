#!/usr/bin/env bash
# Stop Welcome Local and the Bluetooth helper started by install.sh.
set -euo pipefail
if [ "$(uname -s)" = Darwin ] && [ -f "$HOME/Library/LaunchAgents/local.welcome.app.plist" ]; then
  launchctl bootout "gui/$(id -u)" "$HOME/Library/LaunchAgents/local.welcome.app.plist" >/dev/null 2>&1 || true
  launchctl bootout "gui/$(id -u)" "$HOME/Library/LaunchAgents/local.welcome.bluetooth.plist" >/dev/null 2>&1 || true
  echo "Stopped. It starts again when you open Welcome from Applications or log in."
  exit 0
fi
name=${WELCOME_NAME:-welcome-local}
state=${XDG_STATE_HOME:-$HOME/.local/state}/welcome-local
engine=${WELCOME_ENGINE:-$(command -v docker || command -v podman)}
"$engine" stop "$name" >/dev/null 2>&1 || true
if [ -f "$state/helper.pid" ]; then
  pid=$(cat "$state/helper.pid")
  if grep -q bluetooth-helper "/proc/$pid/cmdline" 2>/dev/null; then kill "$pid"; fi
  rm -f "$state/helper.pid"
fi
echo "Stopped."
