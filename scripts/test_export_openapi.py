import tempfile
import unittest
from pathlib import Path

from export_openapi import build_index


class DocsIndexTest(unittest.TestCase):
    def test_index_preserves_tagged_versions_and_relative_links(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for tag in ("v1.6.0", "v1.7.0"):
                folder = root / tag
                folder.mkdir()
                (folder / "index.html").write_text("docs")
                (folder / "openapi.json").write_text("{}")
            build_index(root, "v1.7.0")
            index = (root / "index.html").read_text()
            self.assertIn('href="./v1.6.0/openapi.json"', index)
            self.assertIn('href="./v1.7.0/"', index)
            self.assertIn("Selected release v1.7.0", index)

    def test_missing_selected_version_is_rejected(self):
        with (
            tempfile.TemporaryDirectory() as directory,
            self.assertRaisesRegex(ValueError, "missing"),
        ):
            build_index(Path(directory), "v1.6.0")
