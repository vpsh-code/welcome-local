
## Unreleased — README fixes
- Architecture picture: the Camera box is wide enough for its text.
- README: how to use the streams with Frigate (the page's Frigate panel), and a plain statement that Apple Home over WireGuard does not work yet.
- `compose.frigate.yaml`: bridge-only forwarder so a Frigate container on the same machine can read the streams (hardware: running on a Frigate host, pairing pending).
- `pair.sh` / `install.sh --pair`: pair from the terminal on a headless server and print the Frigate lines (discovery step verified on a Frigate host; PIN step pending hardware).
- `pair.sh --import` / `--release`: terminal wrappers over the app's own import and authenticated-release endpoints (session token kept in a 0600 temp file, never printed). Verified on a Frigate host: auth path works (release of an unknown camera is refused with no change); a real import needs the camera's network announced to the machine (mDNS) and is pending hardware.
- Public README rewritten: shorter, icon-led, two clear ways (web page / terminal), a new "two ways" picture, details folded away.
- `pair.sh --wifi`: Wi-Fi setup over Bluetooth from the terminal (`scripts/platform/bt-wifi-cli.py`), then pairing. Source + unit tests (fake helper, 5 pass) + real-helper scan and network listing verified; the full join on a camera in setup mode is pending hardware acceptance.
- `pair.sh --wifi`: when the computer cannot list Wi-Fi networks (no card or NetworkManager), the network name is typed instead of stopping (test added, 6 pass).
- `netatmo-local wifi-setup` (Rust, Linux and Mac): the Wi-Fi step is now one shared implementation; the Python client was removed. `pair.sh --wifi` calls it in the container (Linux) or the native binary (Mac, Wi-Fi step only). `install.sh` offers to install `bluez` when an adapter exists without it (asks first; never silent). 6 unit tests with a fake helper; the real helper's scan verified; package install verified only with fake package managers.
- Fixed: the installer's Bluetooth-tools offer was called inside the Mac installer, where it is not defined ("offer_bluetooth_tools: command not found"); it now runs on the Linux path. Added `scripts/test-install-dry-run.sh` (Linux and simulated Mac) to CI.
- Windows removed from the plan and the documentation (supported platforms: Linux and Apple Silicon Mac).
