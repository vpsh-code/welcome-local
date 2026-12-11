#!/usr/bin/env bash
# Guards the installer: its dry run must work on Linux and on a (simulated) Apple Silicon Mac and
# must never hit "command not found" (a function called before it is defined).
set -euo pipefail
cd "$(dirname -- "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
printf '#!/bin/sh\ncase "$1" in -s) echo Darwin;; -m) echo arm64;; *) /usr/bin/uname "$@";; esac\n' > "$tmp/uname"
chmod +x "$tmp/uname"
for label in linux mac; do
  if [ "$label" = mac ]; then out=$(PATH="$tmp:$PATH" ./install.sh --dry-run 2>&1) ; else out=$(./install.sh --dry-run 2>&1); fi
  case "$out" in *"command not found"*) echo "FAIL ($label): $out"; exit 1 ;; esac
  case "$out" in *"Dry run: nothing was changed."*) echo "ok: $label dry run" ;; *) echo "FAIL ($label): $out"; exit 1 ;; esac
done
