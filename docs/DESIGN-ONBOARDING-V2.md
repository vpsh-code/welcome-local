# Onboarding and GUI v2 — design (draft for review)

Status: design only. Nothing here is implemented or physically verified.
Evidence classes follow AGENTS.md: source, unit, synthetic, physical.

## 1. Goals

1. A camera goes from "plugged in" to "playing in Frigate / Apple Home" with
   almost no reading.
2. Same product on Linux, macOS and Windows hosts, installed as one Docker
   image (target ≤ 50 MB image; ≤ 25,000,000 bytes application payload remains
   the engineering gate).
3. Failures name the actual stage. No generic "setup failed".
4. Original playback survives enhancement failure.

Primary path (maintainer and most self-hosters): **Ethernet → discover →
pair → verified media → Frigate URLs → Apple Home QR.**
Secondary path (customer experience testing): **Bluetooth → Wi-Fi.**

Non-goals: Netatmo cloud, Netatmo account, remote Apple Home access (separate
unresolved research), USB provisioning (no protocol known).

## 2. Evidence the design rests on

| Fact | Source | Class |
|---|---|---|
| Camera exposes Bluetooth Classic RFCOMM (SDP UUID 0000cafe-…), not BLE | ENGINEERING-HISTORY BLUETOOTH-SDP | physical |
| Web Bluetooth is BLE-only, so the browser cannot provision | platform fact | n/a |
| Docker Desktop (mac/Win) cannot reach host Bluetooth/USB; Linux can | Docker FAQ | external |
| Camera sends SRTP to the controller; routed UDP must be allowed | 2026-12-10 torch/firewall run | physical |
| Camera accepts SetupEndpoints on Ethernet with the lifecycle patch | 2026-12-10 | physical |
| Original audio is Opus 8/16/24 kHz; browser offers 48 kHz | 2026-12-10 | source + synthetic |
| Monitoring light is HAP characteristic 21D, readable/writable | 2026-12-10 | physical (protocol read-back; LED not yet visually confirmed) |
| Native GUI backend has no Apple Home routes | src/native_gui.rs | source |

## 3. Architecture

```
 browser ──HTTP(S) loopback/LAN──► controller (Rust, in image)
                                    ├─ go2rtc (compact, patched)  ── camera (HAP :5001, SRTP ◄ UDP)
                                    ├─ ffmpeg + LADSPA enhancement
                                    └─ companion API client (optional)
 host companion (tiny, mac/Win; Linux uses it only for Bluetooth if needed)
      ├─ mDNS browse  (_hap._tcp)  → posts cameras to controller
      ├─ mDNS advertise (_hap._tcp for Apple Home accessory)
      ├─ Bluetooth Classic RFCOMM scan/SDP/provision
      └─ host.info: LAN IPv4, prefix, interface
```

### 3.1 Linux
Host networking, as today. mDNS and SRTP work natively. Bluetooth through the
existing host helper socket until the companion replaces it. No companion
needed for the Ethernet path.

### 3.2 macOS and Windows (Docker Desktop)
No host networking and no Bluetooth. Three consequences, each an explicit risk:

1. **Discovery.** The container cannot see LAN mDNS. The companion browses and
   reports cameras; the user never types an IP.
2. **SRTP return path.** The camera must send UDP to a LAN-reachable address.
   The controller must advertise `host LAN IP : published UDP port` in
   SetupEndpoints, not the container address. Needs an explicit
   `advertise_ip`/port setting supplied by the companion. **Unverified.**
3. **Apple Home accessory.** The HAP server must be advertised via mDNS on the
   LAN. The companion advertises on its behalf. **Unverified.**

If a platform cannot satisfy these, the GUI says so once and offers the
supported alternative. It never silently degrades.

### 3.3 Companion
One small static binary per OS. Loopback only, bearer-token paired with the
controller on first run (token shown only in the local GUI, never in logs).
Operations: `host.info`, `mdns.browse`, `mdns.advertise`, `bt.scan`,
`bt.sdp`, `bt.provision`. Credentials are sent over the loopback channel to
the companion and are never written to disk or logs.
Windows: Winsock RFCOMM. macOS: IOBluetooth (Objective-C shim). Both need
physical tests the maintainer will run (macOS available; Windows borrowed).
Companion size budget: ≤ 6 MB each, counted outside the 25 MB image payload
and reported separately.

## 4. Frontend

- Svelte 5 + Vite, compiled at build time. Runtime is a few KB; no CDN, no
  runtime downloads, no external fonts. Node is a build-time tool only.
- Output is embedded in the controller binary. Lockfile and tool versions are
  recorded in versions.lock; build must be reproducible.
- Budget: ≤ 150 KB gzip total JS+CSS+SVG; no raster assets.
- Reduced-motion support, keyboard operable, light/dark.
- Animations: inline SVG/CSS. **Reset timings, orientation and LED sequences
  are not invented.** Each animation lists its evidence (docs/EXPERIMENT
  records or Netatmo help pages) or is marked `UNVERIFIED` and not shipped.

## 5. Screens

1. **Home.** Camera tiles with live preview, name, online dot. One "+" tile.
2. **Add.** Cameras already on the LAN appear by themselves (Ethernet or
   Wi-Fi). Tap one. If none appear after ~10 s: "Plug in Ethernet and power"
   illustration and a "Use Wi-Fi setup" link.
3. **Pair.** Sticker PIN, masked, one field. Existing pairing with another
   controller is detected and explained (needs reset; confirmation required;
   never automatic).
4. **Checking.** Four ticks, each verified on real data: Connected → Media
   arriving → Video decoded → Audio decoded. Only then "Done". Never "done"
   from pairing alone.
5. **Name.** One field.
6. **Camera page.** Live player with Original / Enhanced switch; monitoring
   light toggle with camera read-back; collapsible **Frigate** (copy-ready
   go2rtc + camera YAML with actual host, ports, stream ids) and **Apple Home**
   (QR shown only when expanded; pairing state; recovery).
7. **Wi-Fi setup (secondary).** Bluetooth check → LED confirmation animation →
   scan → select 2.4 GHz SSID or "Other network" → masked password →
   stages: Connecting → Address → Found camera → continue to Pair.

### 5.1 Network sanity (all paths)
After discovery, compare the camera IPv4 with the host LAN IPv4/prefix from
`host.info`. Different subnet: show "Camera and computer are on different
networks. Move one so both use the same network." plus a collapsed routed-UDP
note (the firewall requirement we hit on 2026-12-10). Do not claim the
firewall is at fault without a failed media probe.

### 5.2 Error taxonomy (UI strings map 1:1)
bluetooth_unavailable · camera_not_in_setup_mode · camera_not_found ·
bluetooth_connect_failed · wifi_rejected · wifi_not_associated ·
dhcp_missing · camera_unreachable · different_network · already_paired ·
pin_rejected · endpoint_rejected (HAP -70412, include status) ·
media_not_arriving · decode_failed · enhancement_failed (original still plays).

## 6. Backend changes required

| Item | Why |
|---|---|
| `/api/host`, `/api/network-check` | subnet comparison |
| Apple Home routes in the native backend (prepare, publish, qr, state) | primary user goal; currently absent |
| Persist `advertise_ip` and SRTP port | mac/Win return path |
| Media verification endpoint (frames/audio counted from RTSP) | "Done" gate |
| Companion client + pairing | mac/Win discovery, Bluetooth |
| Package `camera-led` in image and tarball; no external `timeout`/`kill` | light control; scratch image |
| Wi-Fi scan result relay from camera over RFCOMM | SSID list |

## 7. Size budget (to be measured, not assumed)

| Component | Now |
|---|---|
| Controller (release) | 3.76 MB measured |
| go2rtc compact | 15.09 MB measured |
| camera-led helper | 5.12 MB measured (candidate for folding into go2rtc build to share code) |
| DeepFilterNet LADSPA | 11.05 MB (recorded 2026-12-10, not remeasured) |
| FFmpeg compact | in image; not remeasured |
| Frontend | target ≤ 0.15 MB gzip |
| Image (scratch) | 31.1 MB listed |

Sum of the first four exceeds 25 MB; folding `camera-led` into the existing
binary (second subcommand sharing the HAP package) is the first reduction to
try. Footprint changes get regression-matrix lines.

## 8. Test plan

| Layer | Checks |
|---|---|
| Unit | error mapping, subnet comparison, QR payload, YAML generation |
| Synthetic | fake camera for pair/verify; companion protocol with scripted peers |
| Physical, Linux (ThinkPad) | Ethernet → pair → verified media → light → Frigate URL reachable → Apple Home QR scans on iPhone |
| Physical, macOS | companion + Docker Desktop: discovery, SRTP return path, Apple accessory mDNS |
| Physical, Windows | same, plus Bluetooth RFCOMM |
| Physical, Wi-Fi (disposable `disposable-net` SSID) | Bluetooth → scan → join → DHCP → pair |
| Negative | wrong PIN, wrong password, no DHCP, unplug mid-setup, cancel, restart, previously paired recovery |

Acceptance is recorded as physical only when real camera video and audio were
observed.

## 9. Phasing

1. Linux Ethernet path in the new UI (Home, Add, Pair, Checking, Camera page,
   Frigate, light, subnet check). Apple Home routes + QR.
2. Companion protocol + macOS Ethernet path (discovery, return path, Apple
   mDNS).
3. Windows Ethernet path.
4. Bluetooth/Wi-Fi in the companion (macOS, Windows) and Linux helper
   replacement.
5. Animations with verified evidence; polish; footprint pass.

## 10. Open items

- Reddit coverage was not found; the pain points above come from Netatmo's
  help center and vendor forums only.
- Whether Docker Desktop's published-UDP path accepts camera-initiated SRTP
  with a LAN-IP advertisement is unknown until tested on the Mac.
- Apple accessory mDNS from inside Docker Desktop is unknown.
- Reset and LED animation evidence must be gathered from earlier experiment
  records before any animation ships.
