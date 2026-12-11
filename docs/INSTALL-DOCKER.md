# Docker installation and host support

This is a private AMD64 testbed preview. The Linux container runs the shared Linux application and media engine. Docker Desktop for macOS and Windows runs that Linux container inside a managed VM; host networking, multicast and physical device access differ from native Linux. A successful container start does not prove that the camera can be discovered or that media plays.

## Check the host

Run this read-only report before setup:

```sh
bash scripts/platform/docker-host-check.sh
```

On Linux, Docker host networking may deliver mDNS on the selected host interface. On Docker Desktop, Linux container networking passes through a VM, so multicast discovery may not reach the camera LAN. The helper does not change firewall or Docker permissions. Confirm camera discovery from the application before attempting pairing.

The current container has no supported Bluetooth provisioning adapter on any host. On Linux, device nodes and BlueZ visibility are reported as diagnostics; that does not imply the container can use Bluetooth. macOS and Windows Docker Desktop do not automatically provide USB or Bluetooth hardware to Linux containers. No privileged mode or Docker socket mount is required or recommended.

Ethernet uses DHCP and HomeKit discovery. Use the physical setup PIN for a new pairing or select an existing authorized connection. Bluetooth and USB remain unavailable for credential submission.

## Linux Docker

The Linux AMD64 candidate starts the browser controller by default.

```sh
docker load -i netatmo-welcome-local-0.1.1-private-linux-amd64-docker.tar
docker run -d --name welcome-local --network host --read-only \
  --security-opt no-new-privileges:true --cap-drop ALL \
  --tmpfs /tmp:rw,noexec,nosuid,nodev,size=16m \
  --mount type=volume,source=welcome-local-data,target=/var/lib/netatmo-welcome-local \
  netatmo-welcome-local:0.1.1-onboarding
docker logs welcome-local
docker exec welcome-local /opt/netatmo-welcome-local/netatmo-local gui-link
```

Open the loopback address in the logs and enter the key after the private link's `#`, or paste the entire private link into the same local browser. Treat its key as a password. It changes when the controller starts. The installation runs as UID 65532 and requires a private persistent volume. Preserve that volume across container replacement.

For headless service deployments, pass `main` after the image name. Use the separate `apple` mode only with an existing Apple configuration.

## macOS and Windows Docker Desktop

The same Linux image can run on Docker Desktop only when an image exists for the host CPU architecture. This private preview prioritizes AMD64; check the published artifact manifest before using Apple Silicon or Windows on ARM. Docker Desktop's VM networking may not forward multicast discovery. A bridged or host network configuration available on native Linux is not generally equivalent on Docker Desktop. The required discovery and media path has not been validated on these platforms.

Mount an absolute host directory as the persistent data path using the syntax accepted by the installed Docker Compose version. Create it first and restrict access to the current user where the host filesystem permits. Do not assume Linux numeric UID/GID mapping controls macOS or Windows file ownership. Do not mount USB devices, Bluetooth adapters or the Docker socket. Use camera Ethernet and existing authorized credentials only; successful pairing, discovery and playback remain platform acceptance tests.

## Acceptance limits

The packaged implementation does not currently provide Docker Desktop hardware passthrough or a host discovery bridge. Docker Desktop multicast discovery, USB/Bluetooth provisioning, end-to-end video playback and audio acceptance remain unverified. Consult the release verification report and known issues before using the testbed with a paired camera.
