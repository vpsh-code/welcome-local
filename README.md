# Welcome Local (preview)

Set up and watch a Netatmo Welcome camera **without the Netatmo cloud or app**. Everything runs on your own computer, in Docker. Unofficial: not affiliated with or endorsed by Netatmo.

**Status: early preview.** Read "What works" before you start.

## Try it

**Mac** (Apple Silicon or Intel):

```
git clone https://github.com/vpsh-code/welcome-local
cd welcome-local
./install.sh
```

The installer shows what it will do and asks first. It downloads the Welcome app (about 10 MB), checks its checksum, adds **Welcome** to your Applications folder and opens it in your browser. It runs only on your Mac. No Docker is needed. `./stop.sh` stops it and `./install.sh --uninstall` removes it. Your cameras are kept.

**Linux:** install [Docker](https://docs.docker.com/get-docker/) or [Podman](https://podman.io/), then run `./install.sh`. It downloads the app image from `ghcr.io/vpsh-code/welcome-local:preview`. Without internet, put `welcome-local-image-*.tar.gz` in the folder instead.

Add a camera with **+**, choose how it connects and follow the screen.

Prefer Docker Compose on Linux? `docker compose up -d`, then open <http://127.0.0.1:1987/>. For Wi-Fi setup over Bluetooth, start `python3 helper/bluetooth-helper.py "$XDG_RUNTIME_DIR/welcome-bluetooth"` and add `-f compose.yaml -f compose.bluetooth.yaml`.

## Something not working?

Run `./doctor.sh`. It checks, in plain words: the app's recent log, whether this computer sees your cameras, what the app itself found, and whether this computer can reach each camera (and why not). Its output has no keys, PINs or passwords, so it is safe to paste into a report. `./doctor.sh network` runs one check only (`log`, `network`, `app`, `blocker`).

## What works

| | Linux | macOS | Windows |
|---|---|---|---|
| Camera on a network cable | tested | built, **not yet tested** | not available yet |
| Wi-Fi setup over Bluetooth | tested | not available yet | not available yet |
| Live view in the browser | tested | built, **not yet tested** | not available yet |
| Enhanced (noise-reduced) audio | yes | **not in this version**, original audio only | not available yet |

On a Mac, macOS asks to let Welcome find devices on your network the first time. Allow it, or cameras cannot be found. The Mac app is an early preview: if something does not work, the exact screen is the useful report.

Docker Desktop on a Mac does not work for Welcome. It cannot reach your network the way the camera needs. Use the native app (`./install.sh` does this by default).

## How a camera is added

- **Network cable:** plug the camera into your router and power it on. It appears by itself. Enter a name and the PIN printed on the camera.
- **Wi-Fi (Linux only for now):** turn the camera upside down, pick your 2.4 GHz network, enter its password, then turn the camera right side up. The Wi-Fi password is sent to the camera over an encrypted Bluetooth link; use a dedicated password for your cameras if you are cautious.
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
