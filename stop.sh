#!/usr/bin/env bash
# Stop Welcome Local and the Bluetooth helper started by start.sh.
set -euo pipefail
name=${WELCOME_NAME:-welcome-local}
state=${XDG_STATE_HOME:-$HOME/.local/state}/welcome-local
docker stop "$name" >/dev/null 2>&1 || true
if [ -f "$state/helper.pid" ]; then
  pid=$(cat "$state/helper.pid")
  if grep -q bluetooth-helper "/proc/$pid/cmdline" 2>/dev/null; then kill "$pid"; fi
  rm -f "$state/helper.pid"
fi
echo "Stopped."
