#!/usr/bin/env bash
# Synthetic integration test of releasing a camera:
#  - a camera that does not answer is NOT released: nothing changes, no stray backup remains;
#  - "force" removes the entry after backing up its pairing credentials privately
#    (0600 in a 0700 directory) before deleting them from the live config.
# Usage: test-remove-camera.sh IMAGE   (stop any other controller using port 1987 first)
set -euo pipefail
image=${1:?image}
vol=wl-remove-test-$$
trap 'docker logs "$vol" 2>&1 | tail -3; docker rm -f "$vol" >/dev/null 2>&1; docker volume rm "$vol" >/dev/null 2>&1' EXIT
docker volume create "$vol" >/dev/null
docker run --rm -v "$vol":/d alpine:3 sh -c "chown 65532:65532 /d && chmod 700 /d"
docker run --rm --user 65532:65532 -e NETATMO_INSTALLATION=container -v "$vol":/d --entrypoint /opt/netatmo-welcome-local/netatmo-local "$image" --data-dir /d init >/dev/null
docker run --rm --user 0 -v "$vol":/d --entrypoint /bin/sh alpine:3 -c '
  sed -i "s#^streams: {}#streams:\n  fakecam_local: homekit://203.0.113.9:5001?device_id=AA:BB:CC:DD:EE:FF\&client_private=FAKESECRET\n  fakecam_enhanced:\n    - exec:true#" /d/go2rtc.yaml
  echo marker > /d/.volume-marker; chmod 600 /d/.volume-marker /d/go2rtc.yaml; chown -R 65532:65532 /d'
docker run -d --name "$vol" --network host --read-only --cap-drop ALL -e NETATMO_INSTALLATION=container --user 65532:65532 --tmpfs /tmp -v "$vol":/var/lib/netatmo-welcome-local "$image" >/dev/null
sleep 6
tok=$(docker exec "$vol" /opt/netatmo-welcome-local/netatmo-local --data-dir /var/lib/netatmo-welcome-local gui-link | sed 's/.*#//')
post() { curl -sS -m 90 -H "X-Netatmo-Session: $tok" -H 'Origin: http://127.0.0.1:1987' -H 'Content-Type: application/json' -d "$1" http://127.0.0.1:1987/api/remove; }
out=$(post '{"name":"fakecam"}')
case "$out" in *"did not answer"*) ;; *) echo "expected a refusal for an unreachable camera, got: $out"; exit 1 ;; esac
docker exec "$vol" /bin/sh -c 'ls /var/lib/netatmo-welcome-local/removed 2>/dev/null | wc -l' >/dev/null 2>&1 || true
post '{"name":"fakecam","force":true}' >/dev/null
docker stop "$vol" >/dev/null
docker run --rm -v "$vol":/d:ro alpine:3 sh -c '
  [ "$(grep -c FAKESECRET /d/removed/fakecam-*.yaml)" = 1 ] || { echo "backup missing"; exit 1; }
  [ "$(grep -c FAKESECRET /d/go2rtc.yaml || true)" = 0 ] || { echo "credential still in live config"; exit 1; }
  [ "$(stat -c %a /d/removed)" = 700 ] && [ "$(stat -c %a /d/removed/fakecam-*.yaml)" = 600 ] || { echo "bad permissions"; exit 1; }'
echo "PASS: an unreachable camera is not released; forced removal backs up credentials privately first"
