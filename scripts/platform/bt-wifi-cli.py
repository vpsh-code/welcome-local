#!/usr/bin/env python3
"""Terminal Wi-Fi setup for a Welcome camera, over the Bluetooth helper (the same helper the page uses).

    bt-wifi-cli.py SOCKET

Finds the camera over Bluetooth, lists the 2.4 GHz networks this computer can see, asks which one and
for its password (hidden), and sends them to the camera. The password is never printed, logged or put on
a command line. Exit 0 when the camera accepted the network, 1 on a failure that was explained, 2 when
the helper is not reachable. `--stdin` reads the answers from standard input (scripts and tests only).
"""
import argparse
import getpass
import json
import socket
import sys


def call(path, request, timeout=200):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(timeout)
        s.connect(path)
        s.sendall(json.dumps(request).encode() + b"\n")
        data = b""
        while not data.endswith(b"\n"):
            chunk = s.recv(65536)
            if not chunk:
                break
            data += chunk
    return json.loads(data)


class Ask:
    def __init__(self, from_stdin):
        self.from_stdin = from_stdin

    def line(self, prompt):
        if self.from_stdin:
            return sys.stdin.readline().rstrip("\n")
        return input(prompt)

    def secret(self, prompt):
        if self.from_stdin:
            return sys.stdin.readline().rstrip("\n")
        return getpass.getpass(prompt)


def choose(ask, items, label, prompt):
    for i, item in enumerate(items, 1):
        print(f"  {i}  {label(item)}")
    while True:
        answer = ask.line(prompt).strip()
        if answer.isdigit() and 1 <= int(answer) <= len(items):
            return items[int(answer) - 1]
        if ask.from_stdin:
            return None
        print("  Type one of the numbers.")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("socket")
    parser.add_argument("--stdin", action="store_true", help="read answers from stdin (scripts and tests)")
    args = parser.parse_args(argv)
    ask = Ask(args.stdin)

    print("Looking for the camera over Bluetooth (about 15 seconds). Power it and put it upright, within a few metres.")
    try:
        reply = call(args.socket, {"op": "scan"})
    except (FileNotFoundError, ConnectionRefusedError):
        print("The Bluetooth helper is not running. ./install.sh starts it on a computer with a Bluetooth adapter.")
        return 2
    if "error" in reply:
        print(reply["error"])
        return 1
    cameras = reply.get("cameras", [])
    if not cameras:
        print("No camera found over Bluetooth. Is it powered, upright and close? A camera already on your network "
              "(or on a cable) does not need this step: run ./pair.sh without --wifi.")
        return 1
    camera = cameras[0] if len(cameras) == 1 else choose(ask, cameras, lambda c: c["address"], "Which camera? ")
    if camera is None:
        return 1
    print(f"Camera found: {camera['address']}")

    print("Looking at the Wi-Fi networks this computer can see (2.4 GHz only: the camera cannot use 5 GHz)...")
    nets = call(args.socket, {"op": "wifi-scan"})
    if "error" in nets:
        # A server often has no Wi-Fi card or NetworkManager to list networks: the name can be typed.
        print(nets["error"] + " You can type the network name instead.")
        nets = {}
    usable = [n for n in nets.get("networks", []) if n.get("allowed", True)]
    if usable:
        net = choose(ask, usable, lambda n: f"{n['ssid']}  (signal {n['signal']})", "Which network? ")
        if net is None:
            return 1
        ssid = net["ssid"]
    else:
        ssid = ask.line("Type the network name (2.4 GHz, WPA2): ").strip()
    if not 1 <= len(ssid.encode()) <= 32:
        print("A Wi-Fi name is 1 to 32 characters.")
        return 1

    password = ask.secret(f"Password for {ssid} (hidden): ")
    if not 8 <= len(password.encode()) <= 63:
        print("This camera needs a WPA2 password of 8 to 63 characters.")
        return 1

    print("Sending the network to the camera. This takes up to 3 minutes; keep the camera close.")
    try:
        result = call(args.socket, {"op": "join", "address": camera["address"], "ssid": ssid,
                                    "password": password, "disposable": True}, timeout=200)
    except (OSError, ValueError):
        print("The helper did not answer. Check its log (./doctor.sh bluetooth) and try again.")
        return 1
    finally:
        password = None
    if result.get("joined"):
        print("The camera accepted the network and is joining it.")
        return 0
    print(result.get("error", "The camera did not join. Check the password and that the network is 2.4 GHz."))
    return 1


if __name__ == "__main__":
    sys.exit(main())
