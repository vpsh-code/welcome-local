#!/usr/bin/env bash
# Synthetic camera and product run on an isolated bridge. No physical pairing is performed.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
image=${1:?Usage: tests/onboarding-docker.sh IMAGE H264-OPUS-MP4}
media=${2:?Provide a synthetic H.264 and Opus MP4}
temporary=$(mktemp -d)
chmod 0755 "$temporary"
name="welcome-onboard-test-$$"
cleanup() {
  docker rm -fv "$name-app" "$name-camera" >/dev/null 2>&1 || true
  docker network rm "$name" >/dev/null 2>&1 || true
  docker image rm "$name-fixture" >/dev/null 2>&1 || true
  rm -r -- "$temporary"
}
trap cleanup EXIT
install -m 0644 "$media" "$temporary/smoke.mp4"
CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o "$temporary/onboarding-smoke" tests/onboarding-smoke.go
cat > "$temporary/go2rtc.yaml" <<'YAML'
api:
  listen: ":1984"
rtsp:
  listen: ":8554"
webrtc:
  ice_servers: []
streams:
  smoke: 'exec:/usr/bin/ffmpeg -hide_banner -loglevel error -re -stream_loop -1 -i /opt/netatmo-welcome-local/smoke.mp4 -map 0:v:0 -map 0:a:0 -c copy -rtsp_transport tcp -f rtsp {output}'
homekit:
  smoke:
    pin: "285-31-407"
    name: Netatmo Welcome Fixture
    category_id: "17"
YAML
cat > "$temporary/Dockerfile" <<'DOCKERFILE'
ARG IMAGE
FROM ${IMAGE}
COPY --chown=65532:65532 --chmod=0644 smoke.mp4 /opt/netatmo-welcome-local/smoke.mp4
COPY --chown=65532:65532 --chmod=0600 go2rtc.yaml /var/lib/netatmo-welcome-local/go2rtc.yaml
DOCKERFILE
docker build --load -q --build-arg "IMAGE=$image" -t "$name-fixture" "$temporary" >/dev/null
docker network create --internal "$name" >/dev/null
docker run -d --name "$name-camera" --network "$name" --cap-drop ALL \
  --security-opt no-new-privileges:true "$name-fixture" main >/dev/null
docker run -d --name "$name-app" --network "$name" --read-only --cap-drop ALL \
  --security-opt no-new-privileges:true --tmpfs /tmp:rw,noexec,nosuid,nodev,size=16m \
  --mount "type=bind,source=$temporary/onboarding-smoke,target=/onboarding-smoke,readonly" "$image" >/dev/null
for _ in {1..20}; do
  if docker exec "$name-app" /opt/netatmo-welcome-local/netatmo-local gui-link >/dev/null 2>&1; then
    docker exec "$name-app" /onboarding-smoke
    docker stop --time 15 "$name-app" >/dev/null
    test "$(docker inspect --format '{{.State.ExitCode}}' "$name-app")" = 0
    exit 0
  fi
  sleep 1
done
echo 'Default container GUI did not start' >&2
exit 1
