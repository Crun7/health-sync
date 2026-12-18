from datetime import datetime, timedelta, timezone
import plistlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import device


class DeviceSigningTests(unittest.TestCase):
    def setUp(self):
        self.cfg = {
            "DEVELOPMENT_TEAM": "test-team",
            "DEVICE_ID": "test-device",
            "DEVICE_PRODUCT_TYPE": "iPhone99,1",
            "HEALTH_BUNDLE_ID": "org.example.test",
            "HEALTH_PROFILE": "Health Sync Test",
        }
        self.now = datetime.now(timezone.utc).replace(tzinfo=None)
        self.doc = {
            "Name": self.cfg["HEALTH_PROFILE"],
            "TeamIdentifier": ["test-team"],
            "ProvisionedDevices": ["test-device"],
            "ExpirationDate": self.now + timedelta(days=5),
            "DeveloperCertificates": [b"dummy"],
            "Entitlements": {
                "application-identifier": "test-team." + self.cfg["HEALTH_BUNDLE_ID"],
                "get-task-allow": True,
                device.HEALTH: True,
            },
        }

    def test_exact_development_profile(self):
        self.assertTrue(device.matches(self.doc, self.cfg))

    def test_reject_other_devices_or_multiple_certs(self):
        for key, val in [("ProvisionedDevices", ["test-device", "other"]), ("ProvisionedDevices", ["other"]),
                         ("TeamIdentifier", ["other"]), ("DeveloperCertificates", [b"a", b"b"]),
                         ("Name", "Other app"), ("ExpirationDate", self.now)]:
            with self.subTest(key=key):
                self.assertFalse(device.matches({**self.doc, key: val}, self.cfg))

    def test_reject_missing_healthkit_or_wildcard(self):
        for key, val in [(device.HEALTH, False), ("get-task-allow", False), ("application-identifier", "test-team.*")]:
            entitlements = {**self.doc["Entitlements"], key: val}
            self.assertFalse(device.matches({**self.doc, "Entitlements": entitlements}, self.cfg))

    def test_never_install_while_sync_is_active(self):
        with patch.object(device, "device", return_value={"runningProcesses": [{}]}):
            for status in ({"running": True}, {}):
                with patch.object(device, "read_status", return_value=status), self.assertRaises(SystemExit):
                    device.require_idle(self.cfg)
            with patch.object(device, "read_status", return_value={"running": False}):
                device.require_idle(self.cfg)

    def test_reject_ambiguous_target(self):
        hardware = {"reality": "physical", "productType": "iPhone99,1", "udid": "test-device"}
        item = {"hardwareProperties": hardware, "connectionProperties": {"pairingState": "paired"}}
        wrong_model = {**item, "hardwareProperties": {**hardware, "productType": "iPhone99,2"}}
        simulator = {**item, "hardwareProperties": {**hardware, "reality": "simulated"}}
        for devices in ([], [item, item], [wrong_model], [simulator]):
            with patch.object(device, "device", return_value={"devices": devices}), self.assertRaises(SystemExit):
                device.target(self.cfg)

    def test_build_has_no_provisioning_permissions(self):
        with patch.object(device, "execute") as command:
            device.build("test-profile", "test-leaf")
        self.assertEqual(command.call_args_list[0].args, ("make", "project"))
        args = command.call_args.args
        self.assertIn("HEALTH_IDENTITY=test-leaf", args)
        self.assertIn("HEALTH_PROFILE=test-profile", args)
        self.assertFalse(any("allowProvisioning" in str(arg) for arg in args))

    def test_missing_config_exits_before_device_access(self):
        with tempfile.TemporaryDirectory() as folder, self.assertRaisesRegex(SystemExit, "local.xcconfig"):
            device.config(Path(folder))

    def test_accepts_matching_local_config_and_rejects_invalid_callback(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            (path / "device.env").write_text("DEVICE_ID=" + "a" * 40 + "\nDEVICE_PRODUCT_TYPE=iPhone99,1\n")
            values = {
                "DEVELOPMENT_TEAM": "A" * 10, "HEALTH_BUNDLE_ID": "org.example.test",
                "HEALTH_PROFILE": "Example Profile", "GOOGLE_CLIENT_ID": "1-test.apps.googleusercontent.com",
                "GOOGLE_REVERSED_CLIENT_ID": "com.googleusercontent.apps.1-test", "DRIVE_OWNER_HASH": "a" * 64,
            }
            file = path / "local.xcconfig"
            file.write_text("\n".join(f"{key} = {val}" for key, val in values.items()))
            self.assertEqual(device.config(path)["HEALTH_PROFILE"], "Example Profile")
            file.write_text(file.read_text().replace("apps.1-test", "apps.wrong"))
            with self.assertRaisesRegex(SystemExit, "callback scheme"):
                device.config(path)

    def test_parse_signed_entitlements(self):
        ent = {"application-identifier": "test-team.org.example.test", device.HEALTH: True}
        self.assertEqual(device.signed_entitlements(plistlib.dumps(ent)), ent)
        typed = (b"[Key] application-identifier\n[Value] [String] test-team.org.example.test\n"
                 b"[Key] com.apple.developer.healthkit\n[Value] [Bool] true\n")
        self.assertEqual(device.signed_entitlements(typed), ent)


if __name__ == "__main__":
    unittest.main()
