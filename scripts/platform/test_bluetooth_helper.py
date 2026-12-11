import importlib.util
import os
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("helper", pathlib.Path(__file__).with_name("bluetooth-helper.py"))
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)

SAMPLE = "\n".join([
    "HomeNet:2437 MHz:95:WPA2",
    "HomeNet:5220 MHz:79:WPA2",
    "disposable-net:2437 MHz:90:WPA2",
    "Cafe\\: Guest:2462 MHz:60:WPA2 WPA3",
    "OpenNet:2412 MHz:80:",
    "WpaThree:2412 MHz:70:WPA3",
    ":2412 MHz:99:WPA2",
    "5GOnly:5180 MHz:90:WPA2",
])


class WifiList(unittest.TestCase):
    def test_only_24ghz_wpa2_named_networks_strongest_first(self):
        os.environ.pop("WELCOME_PROVISION_SSIDS", None)
        names = [n["ssid"] for n in helper.parse_wifi_list(SAMPLE)]
        self.assertEqual(names, ["HomeNet", "disposable-net", "Cafe: Guest"])

    def test_every_network_is_joinable_by_default(self):
        os.environ.pop("WELCOME_PROVISION_SSIDS", None)
        self.assertTrue(all(n["allowed"] for n in helper.parse_wifi_list(SAMPLE)))

    def test_only_allowlisted_networks_are_joinable_when_restricted(self):
        os.environ["WELCOME_PROVISION_SSIDS"] = "disposable-net"
        rows = {n["ssid"]: n["allowed"] for n in helper.parse_wifi_list(SAMPLE)}
        self.assertEqual(rows, {"HomeNet": False, "disposable-net": True, "Cafe: Guest": False})

    def test_join_refuses_other_networks_without_leaking_input(self):
        os.environ["WELCOME_PROVISION_SSIDS"] = "disposable-net"
        out = helper.dispatch({"op": "join", "address": "00:11:22:33:44:55", "ssid": "Home", "password": "secretpass1", "disposable": True})
        self.assertIn("not allowed", out["error"])
        self.assertNotIn("secretpass1", str(out))


if __name__ == "__main__":
    unittest.main()
