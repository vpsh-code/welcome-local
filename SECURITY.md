# Security policy

This is a private development preview, not production-supported public software.

- The main API and RTSP listener are loopback-only and unauthenticated; other local processes can access them. Use a trusted single-purpose host. Do not expose the API, RTSP or WebRTC/SRTP ports to the internet.
- The optional Apple export is experimental. Before pairing, confirm only HomeKit endpoints are exposed on port 1986 and management APIs are blocked. Disable the service if this check fails.
- Store generated camera credentials, private keys, QR codes, backups and logs outside the source tree. No runtime secrets are needed for builds or CI. Avoid debug/trace logs.
- Existing camera pairings are never automatically reset, unpaired or overwritten. A failed pairing request may nevertheless have changed the physical camera state; investigate before retrying.
- The native installer does not install or downgrade FFmpeg. Historic FFmpeg 5.1.6 is a private compatibility baseline, with known vulnerabilities fixed in later Debian packages. See https://security-tracker.debian.org/tracker/ffmpeg and https://lists.debian.org/debian-security-announce/2026/msg00187.html .
- Report security issues through a private channel to the repository maintainer. Never attach credentials, pairing URLs, QR codes, audio/video captures or private network identifiers. A public vulnerability reporting channel will be established before release.

Public distribution is blocked pending dependency vulnerability review, licence/model-weight review, source and binary provenance review, LAN API exposure tests, and an independent fresh-install test.
