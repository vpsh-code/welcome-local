# Wireless and Ethernet checkpoint — 2026-12-08

## Product direction

One Welcome Local product, one local HomeKit pairing identity and one streaming engine for Ethernet and Wi-Fi. Ethernet uses DHCP/discovery; Wi-Fi adds local Bluetooth onboarding before the same DHCP/discovery and authenticated streaming path. Resolve changing addresses by camera identity; do not create a new pairing simply because the address changes. Wireless provisioning remains a research prototype, not an integrated or release-ready onboarding feature.

## Verified on physical hardware

- Independent Bluetooth Classic RFCOMM transport, Wi-Fi scan, WPA2-AES join, automatic DHCP and normal upright operation without Ethernet or the vendor app/account during provisioning.
- The camera retained the provisioned credentials and reconnected automatically to a different physical access point advertising the same SSID and password. No second Bluetooth join or factory reset was needed.
- Ethernet and Wi-Fi have distinct MAC addresses; a wired DHCP reservation must not be assumed to apply to wireless.
- On a hardware AP: all ten initial pings returned; the first was 1080 ms, remaining nine averaged about 8.3 ms. Three HomeKit TCP connections took 7.9, 5.4 and 3.7 ms. mDNS advertised the camera at its new address and port 5001.
- Updating only the host in the existing authenticated HomeKit source preserved pairing; browser displayed wireless 1920x1080 H.264 video. Original audio probed as mono Opus 48 kHz; enhanced audio as stereo Opus 48 kHz. Both decoded to WAV in simultaneous capture. This does not establish audio quality or stable playback.

## Bluetooth protocol research (independent observations)

- Service UUID 0000cafe-c77f-11e2-8b8b-0800200c9a66; resolve RFCOMM channel dynamically from SDP. Channels 4 and 5 observed; do not assume a fixed channel or unique discovery address.
- Short frame: 0x55, one-byte body length, body, additive checksum such that length + body + checksum sums to zero modulo 256. Greeting body 00 38 00 00; acknowledge and open session as documented by the existing transport checkpoint.
- Application envelope outbound 00 43 + transaction ID BE16 + session ID BE16; inbound 00 42; acknowledge incoming transactions. Inner message uses LE16 command and LE16 payload length.
- Wi-Fi init 0x0030; scan 0x0031; scan notification 0x003e (44 bytes: SSID length, channel, security mode, RSSI field, 32-byte SSID field, six-byte BSSID, two trailing bytes of unresolved meaning). Status 0x003f, LE32 zero observed on success.
- Join 0x0033: six LE32 fields [0, security mode, key length, SSID length, 0, 0], SSID bytes, password bytes, trailing 1. Mode 0x84 used for WPA2-AES. Successful join, association and DHCP verified; explicit DHCP command was unnecessary in this test.
- Extended framing, secure Netcom authentication, Bluetooth link encryption, graceful provisioning completion and multi-camera identification remain unverified. Legacy join carries password bytes; only disposable credentials were used. Do not describe this as secure onboarding or use permanent credentials until security is established.

## Wireless regression: FAILED

- Laptop AP: camera average latency about 4.96 s (40% loss), AP-only about 10.57 s (50% loss); independent phone also had substantial jitter. Hardware AP removed initial severe idle latency but the fault recurred under streaming load.
- Previous installed engine: idle 7.9 ms, single stream 211 ms, after viewer exit 1000 ms, after backend stop 8.2 ms. Only one matching UDP header observed in 15 s after shutdown.
- Candidate with SRTP and Opus changes: nominal idle 1665 ms (uncontrolled possible consumer), single stream 3228 ms / 6.7% ping loss, after viewer exit 3269 ms and 3333 matching UDP headers in the capture window. FFmpeg exit 69, 196 frames over 25 s media time, 0.869x, 1098 decoder log lines. Backend shutdown restored low latency after initial transient.
- Browser initially errored, refreshed to video, emitted rapid metallic audio clacking which disappeared on refresh, later errored again. Duplicate players and enhanced RTSP input-open errors observed. Video-only decode succeeded with 46 warning-log lines. Counts are log lines, not necessarily distinct decoder faults.
- These are not controlled A/B comparisons. No proven single root cause. ICMP RTT is not camera-to-browser latency. Sub-second Ethernet-like video is a target, not a verified wireless result.

## Source findings and next engineering work

- HomeKit NewStream starts transmission before SRTP AddSession and callback installation. Fix ordering; make endpoint negotiation, receiver preparation and start separate phases.
- Client.Stop removes SRTP and closes transport without calling camera Stream.Close (SessionCommandEnd). Implement bounded, synchronized, idempotent explicit cleanup on stop, failed startup and reconnect; prevent duplicate session creation. Verify last-consumer teardown, including enhanced FFmpeg consumers.
- Existing candidate includes SRTP socket lifecycle and Opus matching fixes, not the new camera lifecycle fix. Preserve existing regression tests and add tests for partial failures, cancellation, repeated start/stop, and session ownership.
- Default requested video bitrate is 1920 kbps. Measure actual bitrate, RTP sequence/timestamp continuity and loss; compare controlled bitrate settings after lifecycle correction. Test engine alone before frontend and enhancement. Require sustained playback, clean audio, bounded startup/recovery and no orphan media after last consumer exits.
- Restore production using the existing Ethernet-compatible engine and fresh paired identity, not this failed wireless candidate. Keep research private. No APK, decompiled source, passwords, pairing URLs, captures or raw logs in Git.

## Release gate

Wi-Fi onboarding is required before public release; this checkpoint is proof of feasibility, not completion. Integrate the independent provisioning implementation into the shared application only after security and lifecycle work. Preserve Ethernet onboarding as a first-class option. Public release remains blocked by wireless stability, secure provisioning, packaging/security and physical regression validation.
