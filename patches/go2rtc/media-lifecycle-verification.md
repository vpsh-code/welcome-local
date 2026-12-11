# go2rtc media lifecycle patch provenance

- Upstream source: `github.com/AlexxIT/go2rtc`, retained compact checkout.
- Upstream revision: `e220416fd477324be6d4e85491b1b2903a8bf4ee` (go2rtc 1.10.0).
- Patch file: `patches/go2rtc/welcome-local.patch`.
- Patch SHA-256: `64b48ed4a2da960db0f55541eee533a2e36353f354493816f77d74dd6c517c0c`.
- Source additions and edits were made in an isolated worktree based on the pinned revision; the retained checkout and runtime binaries were not modified.

## Lifecycle corrections

The HomeKit producer now creates the camera stream and completes endpoint exchange, registers both local SRTP receive sessions and their socket, then sends `SessionCommandStart`. Setup failures unregister both sessions and send `SessionCommandEnd`; stream start failures also attempt stream termination. Producer stop wakes its bounded connection-deadline wait, ends the camera stream, deletes both SRTP sessions, then closes the HomeKit transport. Camera stream start/end operations are serialized and idempotent.

HomeKit consumers now check both SRTP registration results, roll back video registration if audio registration fails, and unregister both sessions on stop. This allows the shared UDP listener to close after its last session is removed.

The existing FFmpeg path remains shell-free (`exec.CommandContext`) and bounded by context cancellation. This change does not alter its signal policy or claim graceful TERM handling.

## Verification

Focused Go packages were run against the patched isolated source:

```text
go test ./pkg/homekit ./pkg/hap/camera ./pkg/srtp
ok  github.com/AlexxIT/go2rtc/pkg/homekit
ok  github.com/AlexxIT/go2rtc/pkg/hap/camera
ok  github.com/AlexxIT/go2rtc/pkg/srtp
```

`pkg/homekit/consumer_lifecycle_test.go` verifies that stopping a consumer removes both registrations and releases the SRTP listener. Existing focused tests also cover server registration, duplicate SSRC ownership, registration rollback behavior and socket lifecycle. No full Go suite or physical camera test was run for this patch.

The patch is a source patch over the stated upstream revision. It is not a claim that the compact FFmpeg or audio components are reproducibly rebuilt from their full upstream source inputs.

## Compact build for the onboarding candidate

Apply `welcome-local.patch` and `welcome-local-compact.patch` to the pinned upstream revision. The second patch records the selected modules observed in the private compact candidate. It preserves API, RTSP, WebRTC, HLS, MP4, MJPEG, HomeKit, SRTP, FFmpeg and exec. Build with the Go toolchain in `versions.lock`:

```sh
CGO_ENABLED=0 go build -trimpath -buildvcs=false -ldflags='-s -w' -o go2rtc .
```

The compact go2rtc binary SHA-256 is `3de647713559a1dcab96444bd9b74d7082d8ecd71dc557208b6efcee55f386bd` for the controller preflight. The compact FFmpeg and DeepFilterNet runtime files are retained binary dependencies.
