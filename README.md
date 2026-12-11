# Welcome Local

<img src="assets/welcome-icon.svg" width="72" align="right" alt="">

**Watch your Netatmo Welcome camera on your own computer. No account, no cloud, no phone app.**

Unofficial and independent: not affiliated with or endorsed by Netatmo or Legrand. Early preview, tested on one camera model (Welcome, NSC01).

## Why this exists

![The camera talks to a vendor server before the phone app](docs/images/problem.svg)

The Welcome camera is a good piece of hardware. Its official app reaches the camera through the vendor's servers and a VPN-style connection, so it depends on that route working. People on community forums describe streams that stop after a few hours, cameras shown as "unavailable", and integrations that fall back to the cloud route even though the camera sits on the same network ([Home Assistant](https://community.home-assistant.io/t/netatmo-integration-presence-camera-not-working/229528), [Home Assistant](https://community.home-assistant.io/t/is-there-a-problem-with-netatmo-in-the-latest-updates/317551), [Homey](https://community.homey.app/t/netatmo-camera-connection-unavailable/162865.md)). The vendor documents that [cloud features can be unavailable](https://support.legrand.com/hc/en-us/articles/33265526466322-What-to-do-if-our-servers-are-unavailable) during a server incident.

None of that is anyone's fault. It is a design choice. This project makes a different one:

![Welcome Local connects your computer straight to the camera](docs/images/solution.svg)

The camera already speaks a local protocol (HomeKit, on your home network). Welcome Local uses it. Nothing leaves your home after the install.

## Try it

You need a Mac with Apple Silicon, or a Linux computer with Docker or Podman. Then:

```
git clone https://github.com/vpsh-code/welcome-local
cd welcome-local
./install.sh
```

The installer says what it will do and asks first. On a Mac it adds **Welcome** to your Applications folder and opens it in your browser. Press **+** to add a camera and follow the screen.

Something not working? Run `./doctor.sh`. It checks in plain words, and its output holds no keys, PINs or passwords, so it is safe to paste into a report.

## Adding a camera

![The five steps of adding a camera over Wi-Fi](docs/images/setup-flow.svg)

The Wi-Fi name and password go to the camera over an encrypted Bluetooth link. Use a network you are happy to give a camera. A camera that is already set up reconnects with one tap, even after it moves to another network. **Release** (on the camera card) tells the camera to forget this computer, so you can add it somewhere else without a factory reset.

## How it works

![Browser page, controller, media engine, Bluetooth helper, camera](docs/images/architecture.svg)

| Part | What it does | Where |
|---|---|---|
| Browser page | The interface you see. Svelte, served on `127.0.0.1:1987` only. | `ui/` |
| Controller | Setup, pairing, release, recovery, discovery. Rust. | `src/` |
| Media engine | Speaks the camera's protocol and turns it into video for the browser. [go2rtc](https://github.com/AlexxIT/go2rtc) with small patches. | `patches/go2rtc/`, `scripts/build-go2rtc.sh` |
| Enhanced audio | FFmpeg with the [DeepFilterNet](https://github.com/Rikorose/DeepFilterNet) noise filter. | `build/ffmpeg/`, `vendor-src/compact-audio/`, `scripts/build-df-plugin.sh` |
| Bluetooth helper | Sends the Wi-Fi details to the camera. Python on Linux, Swift on a Mac. | `scripts/platform/`, `helper-macos/` |
| Data folder | Camera keys, owner-only. Backed up before any removal. | your home folder |

Rules the code follows: a camera is never forgotten before it has confirmed the unpairing; pairing is never called successful until video really plays; your Wi-Fi password and PIN are never logged. The longer version is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Commands

Run these from the cloned folder.

| Command | What it does |
|---|---|
| `./install.sh` | Shows a plan, asks, then installs and starts Welcome. |
| `./install.sh --yes` | Same, without the question (for scripts). |
| `./install.sh --uninstall` | Removes Welcome. Your cameras are kept. |
| `./install.sh --help` | Prints the options. |
| `./stop.sh` | Stops Welcome (and the Bluetooth helper). |
| `./doctor.sh` | Runs every check below. |
| `./doctor.sh log` | The app's recent log, secrets hidden. |
| `./doctor.sh network` | Does this computer see the cameras? |
| `./doctor.sh app` | What the app itself found, and each camera's state. |
| `./doctor.sh bluetooth` | The Bluetooth helper's log (Mac). |
| `./doctor.sh blocker` | Can this computer reach each camera, and if not, why (includes the Mac firewall). |

The program inside also has a command line (`netatmo-local`), for tinkerers:

| Command | What it does |
|---|---|
| `serve` | Starts the media service without a window. |
| `gui` / `gui-link` | Starts the setup page / prints its private link. |
| `init` | Creates a data folder (never replaces an existing one). |
| `discover` | Lists cameras found on the network. |
| `pair --name N --ip ADDR` | Pairs a camera. The PIN is asked for on the terminal, never as a flag. |
| `repair` | Adds a missing enhanced stream without re-pairing. |
| `status` | Lists configured cameras without showing their keys. |
| `doctor` | Checks the config and the engine. |
| `check-updates`, `versions` | Upstream release metadata / exact pinned versions. |
| `apple-home-enable`, `apple-home-qr`, `apple-home-publish` | Experimental: share a camera with Apple Home. |
| `--data-dir DIR` | Which data folder to use (any command). |

Settings you can change with environment variables:

| Variable | Meaning |
|---|---|
| `WELCOME_VERSION` | Which release the Mac installer downloads. |
| `WELCOME_RELEASE_URL` | Where it downloads from (for a mirror). |
| `WELCOME_IMAGE`, `WELCOME_NAME`, `WELCOME_VOLUME` | The Linux container image, container name and data volume. |
| `WELCOME_ENGINE` | `docker` or `podman`. |

Mac extras, in `~/.welcome-local/`: create an empty file `debug-bluetooth` for a detailed Bluetooth log, or `wifi-power-no-saving` to ask the camera for lower Wi-Fi latency on the next setup.

## What works

| | Linux | Mac (Apple Silicon) | Windows |
|---|---|---|---|
| Camera on a network cable | tested | tested | not yet |
| Wi-Fi setup over Bluetooth | tested | tested | not yet |
| Live video and sound in the browser | tested | tested | not yet |
| Enhanced (noise-reduced) audio | tested | tested | not yet |
| Camera on a different network from the computer | works with router rules ([see below](#cameras-on-another-network)) | same | not yet |

No Intel Macs. Know a gap? That is the invitation below.

### Using it with Frigate

Open a camera in the page and choose **Frigate**. The page shows the stream addresses for that camera and a ready-to-paste `go2rtc` and `cameras` block for your Frigate config, with a Copy button. The original stream is `rtsp://HOST:8554/<name>_local`; if enhanced audio is on there is also `<name>_enhanced`.

**Frigate on the same machine, as a Docker container** (the usual case):

```sh
echo BRIDGE_IP=172.17.0.1 > .env        # your Frigate network's gateway; see the note in the file
docker compose -f compose.yaml -f compose.frigate.yaml up -d
```

Welcome keeps its video on loopback, which a container cannot see. `compose.frigate.yaml` adds a tiny forwarder that listens only on the Docker bridge address, so only containers on that machine can reach it and nothing is opened on your network. Use `rtsp://BRIDGE_IP:8554/<name>_enhanced` in Frigate. Both containers restart with Docker.

**Pairing on a server with no screen:** run `./pair.sh` (or `./install.sh --pair`) on that machine. It finds the unpaired camera, asks for a name and the PIN (typed, never shown or logged), restarts Welcome, checks the engine and prints the exact Frigate lines. Options: `--ip ADDRESS` skips the search, `--name NAME` sets the camera name, `--no-restart` leaves Welcome running, `--show` prints the Frigate lines (and the right address) for cameras that are already paired, so you can always get them again without pairing. `--import NAME --from FILE` takes over a camera that is already paired (for example by go2rtc) using the keys in that file: no PIN, no reset, and the old setup keeps working. `--release NAME` asks the camera to forget Welcome (keys are backed up first), so it can be paired again or moved. Both use the app's own checked code paths.

Frigate on a different machine needs an authenticated listener, which is not built yet ([known issues](docs/KNOWN-ISSUES.md)).

### What does not work yet

- **Apple Home over WireGuard (away from home).** Sharing a camera into Apple Home works on the home network, but sending the stream through a WireGuard tunnel to the Home app does not. Direct TCP to the camera works through the tunnel; the HomeKit video session does not complete. We tested two WireGuard setups and several mDNS approaches and could not make it work without an Apple Home hub. The evidence is in [docs/RESEARCH-HOMEKIT-VPN.md](docs/RESEARCH-HOMEKIT-VPN.md). If you find the missing piece, please say so.

### Cameras on another network

The computer needs to reach the camera on **TCP 5001**, the camera needs to send video back on **UDP 8443**, and **mDNS (UDP 5353)** has to cross between the two networks so the camera can be found. A guest or "client isolation" setting blocks all three. The app says "Different networks" and lists these when it notices.

## Help make it better

Everything needed to build it is here: the controller, the page, the patches and pinned inputs for the engine, the audio filter sources, both Bluetooth helpers and the build scripts.

```
cargo test --locked                      # controller tests
(cd ui && npm ci && npm run build)       # the page
scripts/build-go2rtc.sh linux amd64 out  # the media engine, from the pinned commit + patches
scripts/build-df-plugin.sh out.so        # the enhanced-audio filter
```

The Mac build runs on GitHub's free Mac runners: **Actions, "macOS native build", Run workflow**. It builds everything, checks the audio filter really reduces noise, and can publish a release. `docs/` holds the feature list, known problems, regression table and an engineering history that records failed experiments, so nobody repeats them.

Good places to start: entering a camera's address by hand, a Windows port, USB onboarding, and anything under "Known issues". Run `./doctor.sh` and paste it into your report.

## Licence and credits

MIT or Apache-2.0, your choice, for the code in this repository. It builds on go2rtc, FFmpeg (LGPL), DeepFilterNet, libopus and Svelte. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and [NOTICE.md](NOTICE.md). Security reports: [SECURITY.md](SECURITY.md).
