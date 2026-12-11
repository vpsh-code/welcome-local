import contextlib
import importlib.util
import io
import json
import os
import pathlib
import socket
import tempfile
import threading
import unittest

SPEC = importlib.util.spec_from_file_location("cli", pathlib.Path(__file__).with_name("bt-wifi-cli.py"))
cli = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(cli)


class FakeHelper:
    """Speaks the helper's one-JSON-line protocol."""

    def __init__(self, path, join_reply, no_listing=False):
        self.no_listing = no_listing
        self.requests = []
        self.join_reply = join_reply
        self.server = socket.socket(socket.AF_UNIX)
        self.server.bind(path)
        self.server.listen(4)
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        while True:
            try:
                conn, _ = self.server.accept()
            except OSError:
                return
            with conn:
                req = json.loads(conn.makefile("rb").readline())
                self.requests.append(req)
                op = req["op"]
                if op == "scan":
                    reply = {"cameras": [{"address": "AA:BB:CC:DD:EE:FF"}]}
                elif op == "wifi-scan" and self.no_listing:
                    reply = {"error": "This computer cannot list Wi-Fi networks."}
                elif op == "wifi-scan":
                    reply = {"networks": [{"ssid": "Home", "signal": 70, "allowed": True},
                                          {"ssid": "Other", "signal": 40, "allowed": True}]}
                else:
                    reply = self.join_reply
                conn.sendall(json.dumps(reply).encode() + b"\n")

    def close(self):
        self.server.close()


def run(join_reply, answers, no_listing=False):
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "b.sock")
        helper = FakeHelper(path, join_reply, no_listing)
        out = io.StringIO()
        real_stdin = cli.sys.stdin
        cli.sys.stdin = io.StringIO(answers)
        try:
            with contextlib.redirect_stdout(out):
                code = cli.main([path, "--stdin"])
        finally:
            cli.sys.stdin = real_stdin
            helper.close()
        return code, out.getvalue(), helper.requests


class BtWifiCli(unittest.TestCase):
    def test_success_sends_the_chosen_network_and_never_prints_the_password(self):
        code, out, reqs = run({"joined": True}, "1\nsecret-password-123\n")
        self.assertEqual(code, 0)
        self.assertNotIn("secret-password-123", out)
        join = reqs[-1]
        self.assertEqual((join["op"], join["ssid"], join["address"], join["disposable"]),
                         ("join", "Home", "AA:BB:CC:DD:EE:FF", True))

    def test_second_network_can_be_chosen(self):
        _, _, reqs = run({"joined": True}, "2\nsecret-password-123\n")
        self.assertEqual(reqs[-1]["ssid"], "Other")

    def test_the_helpers_error_is_shown_not_hidden(self):
        code, out, _ = run({"error": "The camera cannot see \"Home\"."}, "1\nsecret-password-123\n")
        self.assertEqual(code, 1)
        self.assertIn("cannot see", out)
        self.assertNotIn("secret-password-123", out)

    def test_short_password_is_refused_before_anything_is_sent(self):
        code, out, reqs = run({"joined": True}, "1\nshort\n")
        self.assertEqual(code, 1)
        self.assertIn("8 to 63", out)
        self.assertFalse(any(r["op"] == "join" for r in reqs))

    def test_a_server_that_cannot_list_networks_lets_you_type_the_name(self):
        code, out, reqs = run({"joined": True}, "TypedNet\nsecret-password-123\n", no_listing=True)
        self.assertEqual(code, 0)
        self.assertEqual(reqs[-1]["ssid"], "TypedNet")
        self.assertIn("type the network name", out.lower())

    def test_missing_helper_gives_a_plain_message(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = cli.main(["/nonexistent/bluetooth.sock", "--stdin"])
        self.assertEqual(code, 2)
        self.assertIn("not running", out.getvalue())


if __name__ == "__main__":
    unittest.main()
