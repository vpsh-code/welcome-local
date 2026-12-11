# Roadmap

## Phase 1 — Preserve and restore

- Canonical Git history and upstream patches.
- Feature and optimization inventory.
- Restore native media delivery.
- Restore monitoring-light control.
- Establish automated parity tests.
- Verify pairing recovery and safe disconnect.

## Phase 2 — Complete Ethernet product

- One-command or one-click installation.
- Automatic discovery and original PIN onboarding.
- Verified video and enhanced audio.
- Frigate RTSP integration.
- Apple Home QR generation and playback.
- Camera lifecycle and recovery controls.
- Encrypted credential backup and migration.

## Phase 3 — Distribution

- [x] Linux AMD64 native DEB, RPM and standalone artifacts built for private testbed reuse; lifecycle acceptance remains pending.
- [x] Linux AMD64 Docker image and Docker-loadable archive; camera playback acceptance remains pending.
- Apple Silicon macOS DMG.
- macOS Docker Desktop installation guidance; discovery and media acceptance pending.
- Windows Docker Desktop installation guidance; discovery and media acceptance pending.
- Release security, provenance and reproducibility.
- ARM64 packages and native validation.

## Phase 4 — Wi-Fi onboarding

Research independent Bluetooth provisioning.
Implement verified platform-specific adapters.
Converge on the same onboarding flow as Ethernet.

## Deferred research

Further specialized gateway size reduction.
Do not sacrifice existing functionality or audio quality.

## 2026-12-09 — Current engineering priorities

Dual-camera wireless onboarding is physically demonstrated.
Next priorities are controlled streaming measurements, explicit
camera-side session termination, secure provisioning, unified
onboarding GUI integration and fresh-pairing validation.

### Repeatable engineering lifecycle

- Implement automated testbed creation.
- Snapshot and rotate per-session recovery state.
- Support single-camera and multi-camera scope.
- Integrate interactive Bluetooth provisioning.
- Implement IPv4 and IPv6 isolation before AP activation.
- Add dependency-aware streaming suspension and recovery.
- Add modular latency, streaming and audio experiments.
- Add baseline versus candidate engine comparisons.
- Preserve experiment evidence across production restoration.
- Verify complete creation-to-restoration physical cycles.

See TESTBED-CLI.md for the proposed command interface.

## Supported platforms (decision 2026-12-11)
Linux and Apple Silicon Macs only. Intel Macs are no longer built or supported. Windows comes later.
