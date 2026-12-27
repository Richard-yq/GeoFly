import plistlib
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import install_iphone as i


def device(udid, state="connected", mode="enabled"):
    return {"hardwareProperties": {"udid": udid}, "connectionProperties": {"tunnelState": state},
            "deviceProperties": {"developerModeStatus": mode}}


def code_of(call, *args):
    try:
        call(*args)
    except i.Problem as p:
        return p.code


class InstallTests(unittest.TestCase):
    def test_paid_team_is_preferred_and_missing_account_is_explained(self):
        free, paid = {"teamID": "FREE", "isFreeProvisioningTeam": True}, {"teamID": "PAID", "isFreeProvisioningTeam": False}
        self.assertEqual(i.pick_team({"IDEProvisioningTeamByIdentifier": {"a": [free], "b": [paid]}}), "PAID")
        self.assertEqual(i.pick_team({"IDEProvisioningTeamByIdentifier": {"a": [free]}}), "FREE")
        self.assertEqual(code_of(i.pick_team, {}), "account")

    def test_only_the_chosen_phone_is_used(self):
        listing = {"result": {"devices": [device("OTHER"), device("MINE")]}}
        self.assertEqual(i.find_device(listing, "MINE")["hardwareProperties"]["udid"], "MINE")
        self.assertEqual(code_of(i.find_device, listing, "GONE"), "device")
        self.assertEqual(code_of(i.find_device, {"result": {"devices": [device("MINE", "unavailable")]}}, "MINE"), "device")
        self.assertEqual(code_of(i.find_device, {"result": {"devices": [device("MINE", mode="disabled")]}}, "MINE"), "devmode")

    def test_only_our_own_profile_is_removed(self):
        with tempfile.TemporaryDirectory() as folder:
            for name in ("T.app.geofly", "T.app.other", "X.app.geofly"):
                body = plistlib.dumps({"Entitlements": {"application-identifier": name}})
                (Path(folder) / f"{name}.mobileprovision").write_bytes(b"\x30\x82" + body + b"\x00sig")
            (Path(folder) / "broken.mobileprovision").write_bytes(b"<?xml junk </plist>")
            i.drop_old_profiles("T.app.geofly", Path(folder))
            self.assertEqual(sorted(p.name for p in Path(folder).iterdir()),
                             ["T.app.other.mobileprovision", "X.app.geofly.mobileprovision", "broken.mobileprovision"])

    def test_identifier_is_kept_for_an_installed_app_and_unique_otherwise(self):
        with patch.object(i, "run", return_value=(0, f"GeoFly {i.BUNDLE} 0.2.0")):
            self.assertEqual(i.bundle_for("U", "TEAM"), i.BUNDLE)
        with patch.object(i, "run", return_value=(0, "no apps")):
            self.assertEqual(i.bundle_for("U", "TEAM"), i.BUNDLE + ".team")

    def test_dropped_install_is_retried_but_a_refused_signature_is_not(self):
        with patch.object(i.time, "sleep"):
            with patch.object(i, "run", side_effect=[(1, "Connection was invalidated"), (0, "")]) as run:
                i.install("U", "app")
                self.assertEqual(run.call_count, 2)
            with patch.object(i, "run", return_value=(1, "0xe8008012")) as run:
                self.assertEqual(code_of(i.install, "U", "app"), "install")
                self.assertEqual(run.call_count, 1)

    def test_first_pairing_needs_a_cable_and_later_ones_do_not(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(i, "SUPPORT", Path(folder)):
            with patch.object(i, "run", return_value=(1, "this iPhone is not connected by USB")):
                self.assertEqual(code_of(i.pair, "U", "tool"), "usb")
            (Path(folder) / "pairings/U.pairing").write_text("x")
            with patch.object(i, "run") as run:
                self.assertFalse(i.pair("U", "tool")[1])
                run.assert_not_called()

    def test_renewal_waits_when_the_app_is_running_or_unknown(self):
        for answer, busy in (((0, "/x/GeoFly.app/GeoFly"), True), ((1, ""), True), ((0, "/x/Maps.app/Maps"), False)):
            with patch.object(i, "run", return_value=answer):
                self.assertEqual(i.is_running("U"), busy)


if __name__ == "__main__":
    unittest.main()
