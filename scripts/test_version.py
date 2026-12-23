import json
import tempfile
import unittest
from pathlib import Path

from version import bump, check, read_version, sync


class VersionTest(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)
        for directory in ("apps/mobile", "apps/admin", "services/api"):
            (self.root / directory).mkdir(parents=True)
        (self.root / "version.json").write_text('{"version":"1.6.0","androidBuild":12}')
        (self.root / "apps/mobile/pubspec.yaml").write_text(
            "name: vibrograph\nversion: 1.0.0+1\n"
        )
        (self.root / "apps/admin/package.json").write_text('{"version":"1.0.0"}')
        (self.root / "apps/admin/package-lock.json").write_text(
            '{"version":"1.0.0","packages":{"":{"version":"1.0.0"}}}'
        )
        (self.root / "services/api/VERSION").write_text("1.0.0\n")

    def tearDown(self):
        self.folder.cleanup()

    def test_all_components_follow_master(self):
        sync(self.root)
        self.assertEqual(check(self.root).tag, "v1.6.0")
        version = bump("minor", self.root)
        self.assertEqual(version.flutter, "1.7.0+13")
        self.assertEqual(read_version(self.root), check(self.root))
        self.assertIn(
            "version: 1.7.0+13", (self.root / "apps/mobile/pubspec.yaml").read_text()
        )
        self.assertEqual(
            json.loads((self.root / "apps/admin/package.json").read_text())["version"],
            "1.7.0",
        )
        self.assertEqual(
            json.loads((self.root / "apps/admin/package-lock.json").read_text())[
                "packages"
            ][""]["version"],
            "1.7.0",
        )
        self.assertEqual(
            (self.root / "services/api/VERSION").read_text().strip(), "1.7.0"
        )

    def test_drift_detected(self):
        sync(self.root)
        (self.root / "services/api/VERSION").write_text("2.0.0\n")
        with self.assertRaisesRegex(ValueError, "differs"):
            check(self.root)

    def test_malformed_master_rejected(self):
        (self.root / "version.json").write_text('{"version":"1.6","androidBuild":12}')
        with self.assertRaises(ValueError):
            sync(self.root)

    def test_patch_and_major_bumps_increment_android_build(self):
        sync(self.root)
        self.assertEqual(bump("patch", self.root).flutter, "1.6.1+13")
        self.assertEqual(bump("major", self.root).flutter, "2.0.0+14")


if __name__ == "__main__":
    unittest.main()
