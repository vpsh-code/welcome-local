
import re
import struct
import subprocess

NETATMO_UUID = "0000cafe-c77f-11e2-8b8b-0800200c9a66"

def parse_channel(output):
    records = re.split(
        r"(?m)(?=^\s*Service RecHandle:)",
        output
    )

    channels = set()

    for record in records:
        if NETATMO_UUID not in record.lower():
            continue

        matches = re.findall(
            r'"RFCOMM"[^\n]*\n\s*Channel:\s*(\d+)',
            record
        )

        channels.update(int(c) for c in matches)

    if len(channels) != 1:
        raise RuntimeError(
            "Netatmo RFCOMM service missing or ambiguous"
        )

    channel = channels.pop()

    if not 1 <= channel <= 30:
        raise RuntimeError("Invalid RFCOMM channel")

    return channel

def resolve_channel(address):
    if not re.fullmatch(r"(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}", address):
        raise ValueError("Invalid Bluetooth address")

    result = subprocess.run(
        ["sdptool", "browse", address],
        capture_output=True,
        text=True,
        timeout=20,
        check=True,
    )

    channel = parse_channel(result.stdout)
    print(f"PASS: SDP resolved RFCOMM channel {channel}")
    return channel

from getpass import getpass
import os
import socket
import time

def encode(payload):
    if not 2 <= len(payload) <= 255:
        raise ValueError("Invalid payload length")
    body = bytes([len(payload)]) + payload
    return b"\x55" + body + bytes([(-sum(body)) & 255])

def read_exact(sock, size):
    data = bytearray()
    while len(data) < size:
        chunk = sock.recv(size - len(data))
        if not chunk:
            raise ConnectionError("Camera closed connection")
        data.extend(chunk)
    return bytes(data)

def receive(sock):
    if read_exact(sock, 1) != b"\x55":
        raise ValueError("Unexpected frame marker")

    length = read_exact(sock, 1)

    if length == b"\x00":
        length += read_exact(sock, 2)
        size = int.from_bytes(length[1:], "big")
    else:
        size = length[0]

    if not 2 <= size <= 1024:
        raise ValueError("Unexpected frame size")

    payload = read_exact(sock, size)
    checksum = read_exact(sock, 1)

    if sum(length + payload + checksum) & 255:
        raise ValueError("Invalid checksum")

    return payload

def send(sock, payload):
    packet = encode(payload)
    sock.sendall(packet)


def wifi_power_mode():
    mode = os.environ.get("NETATMO_WIFI_POWER", "default")
    modes = {"default": 1, "no-saving": 0}
    if mode not in modes:
        raise ValueError("Invalid Wi-Fi power mode")
    return modes[mode]


def dhcp_request():
    import struct
    return struct.pack("<HHI", 0x0034, 4, 30000)


def network_check_request():
    import struct
    return struct.pack("<HHI", 0x003a, 4, 0)


def network_transaction(sock, transaction, request):
    import struct

    transaction_id = transaction.to_bytes(2, "big")

    send(sock, b"\x00\x43" +
         transaction_id +
         b"\x00\x01" + request)

    deadline = time.monotonic() + 40

    for _ in range(32):
        remaining = deadline - time.monotonic()

        if remaining <= 0:
            raise TimeoutError("Network transaction timed out")

        sock.settimeout(remaining)
        answer = receive(sock)

        if answer[:2] == b"\x00\x41":
            if (
                len(answer) != 6
                or answer[2:4] != transaction_id
                or answer[4] != 0
                or answer[5] != 0x43
            ):
                raise RuntimeError("Transport rejected transaction")

            continue

        if len(answer) < 10 or answer[:2] != b"\x00\x42":
            raise RuntimeError("Unexpected network response")

        if answer[4:6] != b"\x00\x01":
            raise RuntimeError("Unexpected application session")

        send(sock, b"\x00\x02" +
             answer[2:4] + b"\x00\x42")

        command, length = struct.unpack_from("<HH", answer, 6)
        data = answer[10:]

        if command != 0x003f or length != 4 or len(data) != 4:
            raise RuntimeError("Invalid network acknowledgement")

        status = struct.unpack("<i", data)[0]

        if status != 0:
            raise RuntimeError(
                f"Network operation rejected: {status}"
            )

        return

    raise RuntimeError("Network response limit reached")


def validate_disposable_network(ssid, password):
    if not 1 <= len(ssid) <= 32:
        raise ValueError("Invalid SSID byte length")
    if not 8 <= len(password) <= 63:
        raise ValueError("Invalid test password length")


def request_authenticated_encryption(sock):
    sock.setsockopt(274, 4, struct.pack("BB", 3, 0))


def verify_authenticated_encryption(sock):
    level, _ = struct.unpack("BB", sock.getsockopt(274, 4, 2))
    if level < 3:
        raise RuntimeError("Required Bluetooth security unavailable")
    output = subprocess.check_output(["hcitool", "con"], text=True, timeout=5)
    address = os.environ["NETATMO_ADDRESS"].upper()
    if not any(address in line.upper() and {"AUTH", "ENCRYPT"}.issubset(line.split()) for line in output.splitlines()):
        raise RuntimeError("Active authenticated encryption not verified")


def main():
    import argparse
    parser = argparse.ArgumentParser(description="Set up a camera Wi-Fi network over Bluetooth")
    parser.add_argument("--disposable-test-network", action="store_true", required=True,
                        help="Confirm isolated disposable credentials; transport security is unverified")
    parser.add_argument("--password-stdin", action="store_true")
    args = parser.parse_args()
    assert encode(bytes.fromhex("00 38 00 00")) == bytes.fromhex(
        "55 04 00 38 00 00 c4"
    )

    with socket.socket(
        socket.AF_BLUETOOTH,
        socket.SOCK_STREAM,
        socket.BTPROTO_RFCOMM
    ) as sock:
        sock.settimeout(15)
        request_authenticated_encryption(sock)
        sock.connect((os.environ["NETATMO_ADDRESS"], resolve_channel(os.environ["NETATMO_ADDRESS"])))
        verify_authenticated_encryption(sock)
        print("PASS: RFCOMM connected")

        greeting = receive(sock)

        if len(greeting) != 4 or greeting[:2] != b"\x00\x38":
            raise SystemExit("STOP: Unexpected greeting")

        print("PASS: Camera greeting validated")

        # Acknowledge the received transaction.
        send(sock, b"\x00\x02" + greeting[2:4] + b"\xff\x38")

        time.sleep(0.1)

        # Open application session 1, protocol index 1.
        send(sock, bytes.fromhex("00 3f 00 00 00 01 01"))

        sock.settimeout(5)

        for _ in range(4):
            try:
                response = receive(sock)
            except TimeoutError:
                print("Response timeout")
                break

            if (
                len(response) == 6
                and response[:2] == b"\x00\x41"
                and response[2:4] == b"\x00\x00"
                and response[5] == 0x3f
            ):
                print("Session acknowledgement status:", response[4])
                if response[4] == 0:
                    print("PASS: Application session opened")
                    print("=== WIFI INITIALIZATION ===")

                    # Transaction 1, application session 1.
                    send(sock, bytes.fromhex(
                        "00 43 00 01 00 01 30 00 00 00"
                    ))

                    for attempt in range(4):
                        try:
                            reply = receive(sock)
                        except TimeoutError:
                            print("Netcom receive timeout")
                            break

                        if reply[:2] == b"\x00\x41":
                            print("Transport acknowledgement")

                        elif reply[:2] in (
                            b"\x00\x42", b"\x00\x43"
                        ):
                            if len(reply) < 6:
                                raise ValueError("Short application frame")

                            print("Application data received")

                            send(sock,
                                b"\x00\x02" +
                                reply[2:4] +
                                b"\x00" +
                                reply[1:2]
                            )
                            if reply[6:] != bytes.fromhex(
                                "3f 00 04 00 00 00 00 00"
                            ):
                                raise SystemExit("STOP: Wi-Fi init unsuccessful")

                            print("PASS: Wi-Fi initialized")
                            print("=== CAMERA WIFI SCAN ===")

                            send(sock, bytes.fromhex(
                                "00 43 00 02 00 01 31 00 00 00"
                            ))

                            sock.settimeout(30)
                            networks = set()
                            target_security = None

                            for _ in range(256):
                                message = receive(sock)

                                if message[:2] == bytes.fromhex("00 41"):
                                    if len(message) != 6 or message[4] != 0:
                                        raise SystemExit("STOP: Transport rejected")
                                    continue

                                if message[:2] != bytes.fromhex("00 42"):
                                    raise SystemExit("STOP: Unexpected transport frame")

                                if len(message) < 10:
                                    raise SystemExit("STOP: Short Netcom message")

                                send(sock,
                                    bytes.fromhex("00 02") +
                                    message[2:4] +
                                    bytes.fromhex("00 42")
                                )

                                command = int.from_bytes(message[6:8], "little")
                                length = int.from_bytes(message[8:10], "little")
                                data = message[10:]

                                if len(data) != length:
                                    raise SystemExit("STOP: Payload length mismatch")

                                if command == 0x003e:
                                    if len(data) != 44 or data[0] > 32:
                                        raise SystemExit("STOP: Unknown network format")

                                    ssid = data[4:4 + data[0]].decode(
                                        "utf-8", errors="replace"
                                    )

                                    if ssid:
                                        networks.add(ssid)
                                        if ssid == os.environ["NETATMO_SSID"]:
                                            target_security = data[2]

                                elif command == 0x003f:
                                    status = int.from_bytes(data, "little")
                                    print("Scan result:", status)
                                    print("Unique SSIDs:", len(networks))

                                    if len(data) != 4 or status != 0:
                                        raise SystemExit("STOP: Scan unsuccessful")

                                    print("PASS: Camera Wi-Fi scan complete")
                                    if target_security != 0x84:
                                        raise SystemExit(
                                            "STOP: Test AP missing or unexpected security mode"
                                        )

                                    print("PASS: Target SSID found with WPA2-AES")
                                    print("=== WIFI ASSOCIATION ===")

                                    ssid = os.environ["NETATMO_SSID"].encode("utf-8")
                                    password = (input() if args.password_stdin else getpass("Disposable Wi-Fi password: ")).encode("utf-8")

                                    validate_disposable_network(ssid, password)

                                    payload = struct.pack(
                                        "<6I",
                                        0, target_security,
                                        len(password), len(ssid), 0, 0
                                    ) + ssid + password + bytes([wifi_power_mode()])

                                    request = struct.pack(
                                        "<HH", 0x0033, len(payload)
                                    ) + payload

                                    send(sock,
                                        bytes.fromhex("00 43 00 03 00 01")
                                        + request
                                    )

                                    print("Wi-Fi join request transmitted")
                                    sock.settimeout(45)

                                    for _ in range(32):
                                        answer = receive(sock)

                                        if answer[:2] == bytes.fromhex("00 41"):
                                            if len(answer) != 6 or answer[4] != 0:
                                                raise SystemExit("STOP: Transport rejected join")
                                            continue

                                        if len(answer) < 10 or answer[:2] != bytes.fromhex("00 42"):
                                            raise SystemExit("STOP: Unexpected transport response")

                                        send(sock,
                                            bytes.fromhex("00 02") +
                                            answer[2:4] +
                                            bytes.fromhex("00 42")
                                        )

                                        command, length = struct.unpack_from("<HH", answer, 6)
                                        data = answer[10:]

                                        if command != 0x003f or length != 4 or len(data) != 4:
                                            raise SystemExit("STOP: Unexpected join response")

                                        status = int.from_bytes(data, "little", signed=True)
                                        print("Wi-Fi join result:", status)
                                        if status != 0:
                                            raise SystemExit("STOP: Join rejected")

                                        print("=== DHCP CONFIGURATION ===")
                                        network_transaction(sock, 4, dhcp_request())
                                        print("PASS: Explicit DHCP completed")
                                        print("=== NETWORK CHECK ===")
                                        network_transaction(sock, 5, network_check_request())
                                        print("PASS: Network check completed")
                                        return
                                        break
                                    else:
                                        raise SystemExit("STOP: No join result")

                                    break
                                else:
                                    raise SystemExit("STOP: Unexpected Netcom command")
                            else:
                                raise SystemExit("STOP: Scan frame limit reached")

                            break

                else:
                    print("STOP: Session rejected")
                break

    raise SystemExit("STOP: Provisioning incomplete")

if __name__ == "__main__":
    main()
