import importlib.util
import pathlib
import socket
import struct
import unittest
from unittest.mock import Mock, patch

path = pathlib.Path(__file__).with_name("wifi-provision.py")
spec = importlib.util.spec_from_file_location("provision", path)
provision = importlib.util.module_from_spec(spec)
spec.loader.exec_module(provision)


def record(channel, uuid=None):
    uuid = uuid or provision.NETATMO_UUID
    return f'''
Service RecHandle: 0x10001
Service Class ID List:
  UUID 128: {uuid}
Protocol Descriptor List:
  "L2CAP" (0x0100)
  "RFCOMM" (0x0003)
    Channel: {channel}
'''


class ProvisionTests(unittest.TestCase):
    def test_dynamic_channels(self):
        for channel in range(1, 31):
            with self.subTest(channel=channel):
                self.assertEqual(
                    provision.parse_channel(record(channel)),
                    channel
                )

    def test_unrelated_service(self):
        output = record(9, "unrelated") + record(4)
        self.assertEqual(provision.parse_channel(output), 4)

    def test_missing_service(self):
        with self.assertRaises(RuntimeError):
            provision.parse_channel(record(5, "unrelated"))

    def test_ambiguous_service(self):
        with self.assertRaises(RuntimeError):
            provision.parse_channel(record(4) + record(5))

    def test_invalid_channels(self):
        for channel in (0, 31, 255):
            with self.assertRaises(RuntimeError):
                provision.parse_channel(record(channel))

    def test_duplicate_channel(self):
        self.assertEqual(
            provision.parse_channel(record(5) + record(5)), 5
        )

    def test_disposable_network_lengths(self):
        provision.validate_disposable_network(b"a" * 32, b"b" * 63)
        for ssid, password in [(b"", b"b" * 8), (b"a" * 33, b"b" * 8),
                               (b"a", b"b" * 7), (b"a", b"b" * 64)]:
            with self.assertRaises(ValueError):
                provision.validate_disposable_network(ssid, password)

    def test_authenticated_encryption_is_required(self):
        sock = Mock()
        sock.getsockopt.return_value = struct.pack("i", 3)
        provision.request_authenticated_encryption(sock)
        provision.verify_authenticated_encryption(sock)
        sock.setsockopt.assert_called_once_with(
            socket.SOL_BLUETOOTH, socket.BT_SECURITY, struct.pack("i", 3)
        )

    def test_unavailable_security_fails_closed(self):
        sock = Mock()
        sock.setsockopt.side_effect = OSError("unsupported")
        with self.assertRaisesRegex(RuntimeError, "credentials blocked"):
            provision.request_authenticated_encryption(sock)

    def test_unauthenticated_or_unencrypted_link_fails_closed(self):
        sock = Mock()
        for level in (1, 2):
            with self.subTest(level=level), self.assertRaisesRegex(
                RuntimeError, "credentials blocked"
            ):
                sock.getsockopt.return_value = struct.pack("i", level)
                provision.verify_authenticated_encryption(sock)

    def test_invalid_security_response_fails_closed(self):
        sock = Mock()
        sock.getsockopt.return_value = b"\x03"
        with self.assertRaisesRegex(RuntimeError, "credentials blocked"):
            provision.verify_authenticated_encryption(sock)

    def test_known_frame(self):
        self.assertEqual(
            provision.encode(bytes.fromhex("00 38 00 00")),
            bytes.fromhex("55 04 00 38 00 00 c4")
        )

    def test_invalid_frame_lengths(self):
        for size in (0, 1, 256):
            with self.assertRaises(ValueError):
                provision.encode(bytes(size))


if __name__ == "__main__":
    unittest.main()
