import importlib.util
import os
import struct
import unittest

from pathlib import Path
from unittest.mock import Mock, patch

spec = importlib.util.spec_from_file_location(
    "wifi_provision",
    Path(__file__).with_name("wifi-provision.py")
)
provision = importlib.util.module_from_spec(spec)
spec.loader.exec_module(provision)


def transport_ack(transaction=4, status=0):
    return (
        b"\x00\x41"
        + transaction.to_bytes(2, "big")
        + bytes([status, 0x43])
    )


def network_ack(status=0, session=1, command=0x003f):
    return (
        b"\x00\x42\x00\x09"
        + session.to_bytes(2, "big")
        + struct.pack("<HHi", command, 4, status)
    )


class NetworkCompletionTests(unittest.TestCase):

    def test_default_power_mode(self):
        with patch.dict(os.environ, {}, clear=True):
            self.assertEqual(provision.wifi_power_mode(), 1)

    def test_no_power_saving(self):
        with patch.dict(
            os.environ,
            {"NETATMO_WIFI_POWER": "no-saving"}
        ):
            self.assertEqual(provision.wifi_power_mode(), 0)

    def test_invalid_power_mode(self):
        with patch.dict(
            os.environ,
            {"NETATMO_WIFI_POWER": "invalid"}
        ):
            with self.assertRaises(ValueError):
                provision.wifi_power_mode()

    def test_dhcp_request(self):
        self.assertEqual(
            provision.dhcp_request(),
            bytes.fromhex("34 00 04 00 30 75 00 00")
        )

    def test_network_check_request(self):
        self.assertEqual(
            provision.network_check_request(),
            bytes.fromhex("3a 00 04 00 00 00 00 00")
        )

    def test_network_check_transaction(self):
        sock = Mock()

        with patch.object(
            provision, "receive",
            side_effect=[transport_ack(transaction=5), network_ack()]
        ), patch.object(provision, "send") as send:
            provision.network_transaction(
                sock, 5, provision.network_check_request()
            )

        self.assertEqual(
            send.call_args_list[0].args[1],
            bytes.fromhex(
                "00 43 00 05 00 01 "
                "3a 00 04 00 00 00 00 00"
            )
        )


    def run_transaction(self, responses):
        sock = Mock()

        with patch.object(
            provision, "receive", side_effect=responses
        ), patch.object(provision, "send") as send:
            provision.network_transaction(
                sock, 4, provision.dhcp_request()
            )
            return send

    def test_successful_transaction(self):
        send = self.run_transaction([
            transport_ack(),
            network_ack()
        ])

        self.assertEqual(send.call_count, 2)

        self.assertEqual(
            send.call_args_list[0].args[1],
            bytes.fromhex(
                "00 43 00 04 00 01 "
                "34 00 04 00 30 75 00 00"
            )
        )

        self.assertEqual(
            send.call_args_list[1].args[1],
            bytes.fromhex("00 02 00 09 00 42")
        )

    def test_transport_rejection(self):
        with self.assertRaises(RuntimeError):
            self.run_transaction([
                transport_ack(status=1)
            ])

    def test_wrong_transaction(self):
        with self.assertRaises(RuntimeError):
            self.run_transaction([
                transport_ack(transaction=3)
            ])

    def test_network_rejection(self):
        with self.assertRaises(RuntimeError):
            self.run_transaction([
                transport_ack(),
                network_ack(status=-1)
            ])

    def test_wrong_session(self):
        with self.assertRaises(RuntimeError):
            self.run_transaction([
                network_ack(session=2)
            ])

    def test_wrong_command(self):
        with self.assertRaises(RuntimeError):
            self.run_transaction([
                network_ack(command=0x0021)
            ])

    def test_truncated_response(self):
        with self.assertRaises(RuntimeError):
            self.run_transaction([
                network_ack()[:-1]
            ])

    def test_timeout(self):
        with self.assertRaises(TimeoutError):
            self.run_transaction([
                TimeoutError("Synthetic timeout")
            ])

    def test_response_limit(self):
        with self.assertRaises(RuntimeError):
            self.run_transaction([
                transport_ack()
            ] * 32)


if __name__ == "__main__":
    unittest.main()
