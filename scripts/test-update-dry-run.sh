#!/usr/bin/env bash
# Guards ./update.sh without Docker: a fake `docker` stands in for (a) a Compose install, (b) a
# one-container install, (c) no install. Dry runs must name the right commands and change nothing.
set -euo pipefail
root=$(cd "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/work"
cp "$root/update.sh" "$tmp/work/"
cat > "$tmp/bin/docker" <<'F'
#!/bin/sh
case "$FAKE" in
  compose) case "$1" in
    ps) case "$*" in *"-q"*) echo abc123 ;; esac ;;
    inspect) case "$*" in *config_files*) echo "/srv/w/compose.yaml,/srv/w/compose.frigate.yaml" ;; *) echo /srv/w ;; esac ;;
  esac ;;
  single) case "$1" in ps) case "$*" in *"-q"*) ;; *) echo welcome-local ;; esac ;; esac ;;
  none) ;;
esac
F
chmod +x "$tmp/bin/docker"
t() { (cd "$tmp/work" && PATH="$tmp/bin:$PATH" FAKE=$1 WELCOME_ENGINE="$tmp/bin/docker" ./update.sh --dry-run 2>&1); }
out=$(t compose)
case "$out" in *"compose --project-directory /srv/w -f /srv/w/compose.yaml -f /srv/w/compose.frigate.yaml pull"*"up -d"*"Dry run: nothing was changed."*) echo "ok: compose" ;; *) echo "FAIL compose: $out"; exit 1 ;; esac
case "$out" in *"would download: pair.sh"*) ;; *) echo "FAIL scripts: $out"; exit 1 ;; esac
out=$(t single); case "$out" in *"would run: ./install.sh --yes"*) echo "ok: one container" ;; *) echo "FAIL single: $out"; exit 1 ;; esac
out=$(t none) && { echo "FAIL none should exit non-zero"; exit 1; } || case "$out" in *"No Welcome install found"*) echo "ok: no install" ;; *) echo "FAIL none: $out"; exit 1 ;; esac
