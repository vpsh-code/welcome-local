#!/usr/bin/env python3
"""Bluetooth helper: a private Unix socket bridge between the app container and this computer's Bluetooth radio."""
import json
import logging
import os
import pathlib
import re
import signal
import socket
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
ADDRESS = re.compile(r'(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}')
LOG = logging.getLogger("welcome.bluetooth")


def run(args, timeout=25):
    return subprocess.run(args, capture_output=True, text=True, timeout=timeout, check=True).stdout


def safe_provision_error(stdout):
    """Return only known, non-secret errors emitted by the camera setup module."""
    allowed = {
        "Enter a valid camera Bluetooth address",
        "Wi-Fi name must be 1 to 32 bytes",
        "WPA2 password must be 8 to 63 bytes",
        "Choose a visible 2.4 GHz WPA2-Personal (AES) network",
        "Bluetooth provisioning failed. Check the camera and adapter, then retry.",
    }
    for line in reversed(stdout.splitlines()):
        try:
            value = json.loads(line)
        except (json.JSONDecodeError, TypeError):
            continue
        error = value.get("error") if isinstance(value, dict) else None
        if error in allowed:
            return error
    return "Provisioning failed. See helper log for the failed stage."


def allowed_networks():
    """Networks this helper may set up. Any network by default; set WELCOME_PROVISION_SSIDS
    to a comma-separated list to restrict it (for example on a shared test bench)."""
    value = os.environ.get("WELCOME_PROVISION_SSIDS", "*")
    return {n for n in value.split(",") if n} or {"*"}


def network_allowed(ssid, allowed):
    return "*" in allowed or ssid in allowed


def split_nmcli(line):
    """Split a terse nmcli line on unescaped colons."""
    return [f.replace("\\:", ":").replace("\\\\", "\\") for f in re.split(r"(?<!\\):", line)]


def parse_wifi_list(output):
    """2.4 GHz WPA2-capable networks, strongest first, one row per name. No secrets involved."""
    best = {}
    for line in output.splitlines():
        fields = split_nmcli(line)
        if len(fields) < 4:
            continue
        ssid, freq, signal, security = fields[0], fields[1], fields[2], ":".join(fields[3:])
        try:
            mhz = int(freq.split()[0])
            level = int(signal)
        except (ValueError, IndexError):
            continue
        if not ssid or not 2400 <= mhz <= 2500 or "WPA2" not in security:
            continue
        if ssid not in best or level > best[ssid]:
            best[ssid] = level
    allowed = allowed_networks()
    return [{"ssid": n, "signal": best[n], "allowed": network_allowed(n, allowed)}
            for n in sorted(best, key=lambda n: -best[n])]


def dispatch(req):
    if req == {"op": "wifi-scan"}:
        LOG.info("wifi-scan: listing 2.4 GHz networks visible to this computer")
        try:
            output = run(["nmcli", "-t", "-f", "SSID,FREQ,SIGNAL,SECURITY", "device", "wifi", "list", "--rescan", "auto"], 20)
        except (OSError, subprocess.SubprocessError):
            return {"error": "This computer cannot list Wi-Fi networks."}
        return {"networks": parse_wifi_list(output)}

    if req == {"op": "scan"}:
        LOG.info("scan: starting Bluetooth Classic discovery")
        output = run(["bluetoothctl", "--timeout", "15", "scan", "bredr"])
        addresses = set(re.findall(r"Device (" + ADDRESS.pattern + r")", output))
        found = []
        for address in sorted(addresses):
            try:
                info = run(["bluetoothctl", "info", address], 5)
                if "Name: Netatmo Welcome" in info:
                    found.append({"address": address})
            except (OSError, subprocess.SubprocessError) as exc:
                LOG.warning("scan: could not inspect one discovered device (%s)", type(exc).__name__)
        LOG.info("scan: complete; %d compatible camera(s) found", len(found))
        return {"cameras": found}

    if (not isinstance(req, dict) or
            set(req) != {"op", "address", "ssid", "password", "disposable"} or
            req["op"] != "join" or req["disposable"] is not True):
        raise ValueError("Unsupported request")

    address, ssid, password = (req[k] for k in ("address", "ssid", "password"))
    if (not all(isinstance(v, str) for v in (address, ssid, password)) or
            not ADDRESS.fullmatch(address) or not 1 <= len(ssid.encode()) <= 32 or
            not 8 <= len(password.encode()) <= 63 or "\n" in password or "\r" in password):
        raise ValueError("Invalid input")

    if not network_allowed(ssid, allowed_networks()):
        LOG.warning("join: refused; network is not on the disposable-test allowlist")
        return {"error": "This network is not allowed by the helper's network list."}

    LOG.info("join: starting disposable Wi-Fi provisioning")
    env = dict(os.environ, NETATMO_ADDRESS=address, NETATMO_SSID=ssid)
    try:
        result = subprocess.run(
            [sys.executable, str(HERE / "camera-setup.py"),
             "--disposable-test-network", "--password-stdin"],
            input=password + "\n", text=True, capture_output=True, env=env, timeout=180)
    except subprocess.TimeoutExpired:
        LOG.error("join: provisioning timed out after 180 seconds")
        return {"error": "Bluetooth provisioning timed out after 180 seconds."}
    except OSError as exc:
        LOG.error("join: could not start provisioning process (%s)", type(exc).__name__)
        return {"error": "Could not start the Bluetooth provisioning process."}

    if result.returncode:
        error = safe_provision_error(result.stdout)
        LOG.error("join: failed (exit=%d): %s", result.returncode, error)
        return {"error": error}
    LOG.info("join: provisioning completed successfully")
    return {"joined": True}


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: bluetooth-helper.py RUNTIME_DIRECTORY")
    directory = pathlib.Path(sys.argv[1])
    directory.mkdir(mode=0o750, parents=True, exist_ok=True)
    if directory.is_symlink() or directory.stat().st_uid != os.getuid() or directory.stat().st_mode & 0o027:
        raise SystemExit("Use a private user-owned directory with mode 0750")
    path = directory / "bluetooth.sock"
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))  # run cleanup on a normal stop
    if path.is_socket():
        with socket.socket(socket.AF_UNIX) as probe:
            try:
                probe.connect(str(path))
            except ConnectionRefusedError:
                path.unlink()  # stale socket from a helper that was killed
            else:
                raise SystemExit("Another helper is already running")
    with socket.socket(socket.AF_UNIX) as server:
        server.bind(str(path))
        try:
            path.chmod(0o660)
            server.listen(1)
            LOG.info("ready; waiting for app requests (socket=%s)", path)
            while True:
                conn, _ = server.accept()
                with conn:
                    conn.settimeout(190)
                    try:
                        with conn.makefile("rb") as stream:
                            raw = stream.readline(4097)
                        if len(raw) > 4096:
                            raise ValueError("Request too large")
                        req = json.loads(raw)
                        LOG.info("request received: %s", req.get("op", "unknown") if isinstance(req, dict) else "invalid")
                        result = dispatch(req)
                    except Exception as exc:
                        LOG.error("request failed (%s)", type(exc).__name__)
                        result = {"error": "Bluetooth operation failed. See helper output for the failed stage."}
                    try:
                        conn.sendall(json.dumps(result).encode() + b"\n")
                    except OSError as exc:
                        LOG.warning("could not return operation result (%s)", type(exc).__name__)
        finally:
            path.unlink(missing_ok=True)
            LOG.info("stopped; socket removed")


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s", stream=sys.stderr)
    try:
        main()
    except KeyboardInterrupt:
        LOG.info("stopped by user")
