#!/usr/bin/env bash
set -euo pipefail
set +x
if [[ $# != 1 ]]; then
    echo 'Usage: docker-gui-link.sh CONTAINER' >&2; exit 2
fi
command -v docker >/dev/null
[[ $1 =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || exit 2
[[ $(docker inspect --type container --format '{{.HostConfig.NetworkMode}}' "$1") == host ]] || { echo 'Host networking required for the local GUI.' >&2; exit 1; }
url=$(docker exec "$1" /opt/netatmo-welcome-local/netatmo-local gui-link)
[[ $url =~ ^http://127\.0\.0\.1:[0-9]{1,5}/#[0-9a-f]{64}$ ]] || { echo 'Invalid private GUI link.' >&2; exit 1; }
printf '%s\n' "$url"
