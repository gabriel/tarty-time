"""Check TartyTime's contract with the pinned Project Kit without signing or publishing."""

import base64
from contextlib import chdir
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, os.environ["PROJECT_KIT_ROOT"])
from project import Project
from signed import SignedRelease
from xcode_release import check_sparkle_pin, package_lock


class TartyTimeReleaseTests(unittest.TestCase):
    def test_installer_and_worker_use_the_same_feed(self):
        project = Project.load()
        check_sparkle_pin(package_lock(project.name))
        worker = json.loads(Path("website/wrangler.json").read_text())
        self.assertEqual(project.name, "TartyTime")
        self.assertEqual(project.prefix, "TARTYTIME")
        self.assertEqual(worker["vars"], {"APP_NAME": "TartyTime", "ORIGIN": project.domain})
        self.assertEqual(worker["r2_buckets"], [{"binding": "UPDATES", "bucket_name": project.bucket}])
        self.assertEqual(worker["name"], project.domain.removeprefix("https://").split(".")[0])
        self.assertFalse(worker["preview_urls"])
        self.assertEqual(project.workflow, "signed")
        self.assertTrue(project.xcodegen)
        self.assertEqual(project.repo, "gabriel/tarty-time")
        self.assertEqual(project.account, "tarty")
        self.assertEqual(len(base64.b64decode(project.public_key, validate=True)), 32)
        for channel in ("release", "beta"):
            version = "1.0.0" if channel == "release" else "1.0.0-beta.1"
            settings = project.update_info(version, 3, channel)
            self.assertEqual(settings["CFBundleIdentifier"], "dev.fritz.Tarty")
            self.assertEqual(settings["TartyTimeUpdateChannel"], channel)
            self.assertEqual(settings["SUFeedURL"], worker["vars"]["ORIGIN"] + "/appcast.xml")
            self.assertEqual(settings["SUPublicEDKey"], project.public_key)
            self.assertTrue(settings["SUEnableAutomaticChecks"])
            self.assertTrue(settings["SURequireFeedBundleIdentifier"])
            self.assertTrue(settings["SURequireSignedFeed"])
            self.assertTrue(settings["SUVerifyUpdateBeforeExtraction"])
            self.assertFalse(settings["SUAllowsPackageUpdates"])

    def test_only_the_original_keychain_marker_enables_unattended_signing(self):
        with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, {"HOME": home}, clear=True):
            project = Project.load()
            folder = Path(project.credentials_dir).expanduser()
            folder.mkdir(parents=True)
            for other in ("enabled", "hancho-enabled"):
                (folder / other).touch()
            self.assertIsNone(project.credentials())
            (folder / "tarty-enabled").touch()
            self.assertEqual(project.credentials(), folder)

    def test_beta_selection_uses_xcode_version_and_ignores_trials(self):
        project = Project.load()
        release = SignedRelease(project)
        spec = Path("project.yml").read_text()
        version = project.base_version()
        with tempfile.TemporaryDirectory() as tmp, chdir(tmp):
            Path("project.yml").write_text(spec)
            record = Path("dist/trials/9.9.9/work/source.json")
            record.parent.mkdir(parents=True)
            record.write_text('{"version": "9.9.9", "build": 999}')
            first = version + "-beta.1"
            self.assertEqual(release.next_beta({}), (first, 2))
            self.assertEqual(release.next_beta({8: (first, 1, "signature")}), (version + "-beta.2", 9))


if __name__ == "__main__":
    unittest.main()
