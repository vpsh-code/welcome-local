#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname -- "$0")/.."
[[ $EUID != 0 ]] || { echo 'Run as an ordinary user.' >&2; exit 1; }
[[ -x target/release/netatmo-local ]] || { echo 'Build the Rust utility first.' >&2; exit 1; }
if [[ -x "$PWD/.build/camera-led" ]]; then export WELCOME_LOCAL_LED_HELPER="$PWD/.build/camera-led"; fi
if [[ -x "$PWD/.build/led-adapter" ]]; then export WELCOME_LOCAL_LED_ADAPTER="$PWD/.build/led-adapter"; fi
case "${1:-}" in
  '') exec target/release/netatmo-local gui ;;
  --desktop)
    command -v pkg-config >/dev/null && pkg-config --exists webkit2gtk-4.1 gtk+-3.0 javascriptcoregtk-4.1 libsoup-3.0 || {
      echo 'Tauri development libraries missing. Use the browser launcher without --desktop, or install the distribution-specific Tauri 2 prerequisites.' >&2; exit 1; }
    if [[ ! -f desktop/Cargo.lock ]]; then cargo generate-lockfile --manifest-path desktop/Cargo.toml; fi
    cargo build --manifest-path desktop/Cargo.toml --target-dir desktop/target --release --locked
    export NETATMO_GUI_BACKEND="$PWD/target/release/netatmo-local"
    exec desktop/target/release/netatmo-local-desktop ;;
  *) echo 'Usage: scripts/open-setup.sh [--desktop]' >&2; exit 1 ;;
esac
