# Welcome Local (preview)

Set up and watch a Netatmo Welcome camera **without the Netatmo cloud or app**. Everything runs on your own computer, in Docker. Unofficial: not affiliated with or endorsed by Netatmo.

**Status: early preview.** Read "What works" before you start.

## Try it

1. Install and start [Docker](https://docs.docker.com/get-docker/) or [Podman](https://podman.io/) (on a Mac: `podman machine start`).
2. The installer downloads the app image from the GitHub container registry (`ghcr.io/vpsh-code/welcome-local:preview`). Docker or Podman both work. Without internet, put `welcome-local-image-*.tar.gz` in this folder instead.
3. Run:

   ```
   ./install.sh
   ```

   Your browser opens. Press **+**, choose how the camera connects, and follow the screen.

`./stop.sh` stops everything. Your cameras are kept in a Docker volume, so running `./install.sh` again brings them back.

Prefer Docker Compose? `docker compose up -d`, then open <http://127.0.0.1:1987/>. For Wi-Fi setup over Bluetooth on Linux, start `python3 helper/bluetooth-helper.py "$XDG_RUNTIME_DIR/welcome-bluetooth"` and add `-f compose.yaml -f compose.bluetooth.yaml`.

## What works

| | Linux | macOS | Windows |
|---|---|---|---|
| Camera on a network cable | tested | not tested | not tested |
| Wi-Fi setup over Bluetooth | tested | not available yet | not available yet |
| Live view in the browser, enhanced or original sound | tested | not tested | not tested |

Docker Desktop (macOS, Windows) has no access to Bluetooth, and containers there do not sit on your home network the way they do on Linux. Turn on **host networking** in Docker Desktop (Settings, Resources, Network) before trying. If the camera is not found or video does not start on a Mac, that is the finding to report.

The app image is built for Intel/AMD (x86-64). On Apple Silicon it runs under emulation.

## How a camera is added

- **Network cable:** plug the camera into your router and power it on. It appears by itself. Enter a name and the PIN printed on the camera.
- **Wi-Fi (Linux):** turn the camera upside down, pick your 2.4 GHz network, enter its password, then turn the camera right side up. The Wi-Fi password is sent to the camera over an encrypted Bluetooth link; use a dedicated password for your cameras if you are cautious.
- **USB:** not available yet.

A camera that is already set up on this computer reconnects with one tap, even after it moves to another network. A camera you have factory-reset gets a new identity and is added again with its PIN.

## Privacy and safety

- No cloud, accounts or analytics. The app talks only to your camera and your browser.
- The web page is on this computer only (`127.0.0.1`). The first browser that connects is trusted automatically; any other browser shows a short code that you approve from the first one.
- Wi-Fi setup changes the camera's network settings, and adding a camera changes its HomeKit pairing. Do not use a camera you cannot afford to reset.
- Keep Docker volumes private: they contain the camera pairing keys.

## Not included

The application image, the audio model and the source code are not in this repository. This repository contains only the installer, the Docker Compose files and the Linux Bluetooth helper. See `NOTICE.md`.

## Licence and credits

The files in this repository are available under **either the MIT licence or the Apache License 2.0, at your option** (`LICENSE-MIT`, `LICENSE-APACHE`). Anyone may use, modify and redistribute them.

This project stands on go2rtc, FFmpeg, DeepFilterNet, libopus, Svelte and many Rust libraries. They are credited, with their licences and sources, in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
