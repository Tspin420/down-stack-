"""Regression coverage for release names and Windows four-part version metadata."""
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from release_version import read_version


class ReleaseVersionTests(unittest.TestCase):
    def read(self, version, file_version, product_version=None):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "project.godot").write_text(
                'config/version="' + version + '"\n', encoding="utf-8")
            (root / "export_presets.cfg").write_text(
                'application/file_version="' + file_version + '"\n'
                'application/product_version="' + (product_version or file_version) + '"\n',
                encoding="utf-8")
            return read_version(root)

    def test_existing_three_part_release_keeps_its_name(self):
        self.assertEqual(self.read("0.9.2", "0.9.2.0"), "0.9.2")

    def test_hotfix_uses_four_parts_without_appending_a_fifth(self):
        self.assertEqual(self.read("0.9.2.1", "0.9.2.1"), "0.9.2.1")

    def test_both_windows_versions_must_match(self):
        for file_version, product_version in [("0.9.2.0", "0.9.2.1"),
                                              ("0.9.2.1", "0.9.2.0")]:
            with self.subTest(file_version=file_version, product_version=product_version):
                with self.assertRaises(ValueError):
                    self.read("0.9.2.1", file_version, product_version)

    def test_invalid_component_counts_or_suffixes_are_rejected(self):
        for version in ("", "0.9", "0.9.2.1.0", "0.9.2-beta", "0.9.2.1-extra"):
            with self.subTest(version=version):
                with self.assertRaises(ValueError):
                    self.read(version, "0.9.2.1")

    def test_windows_component_overflow_is_rejected(self):
        with self.assertRaises(ValueError):
            self.read("0.9.2.65536", "0.9.2.65536")


if __name__ == "__main__":
    unittest.main()
