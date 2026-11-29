"""Credential-file and prebuilt-integrity regressions; no live service calls."""
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import build_eos
import configure_eos
import stage_eos


class ConfigurationTests(unittest.TestCase):
    def test_missing_secret_does_not_create_or_replace_configuration(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / "config.cfg"
            with self.assertRaises(ValueError):
                configure_eos.write_config(target, {})
            self.assertFalse(target.exists())
            target.write_text("existing")
            with self.assertRaises(ValueError):
                configure_eos.write_config(target, {})
            self.assertEqual(target.read_text(), "existing")

    def test_control_characters_cannot_inject_configuration(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / "config.cfg"
            with self.assertRaises(ValueError):
                configure_eos.write_config(target, {"EOS_CLIENT_SECRET": 'test\n[other]'})
            self.assertFalse(target.exists())

    def test_private_file_and_quoted_values(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / "config.cfg"
            value = 'synthetic"\\credential'
            configure_eos.write_config(target, {"EOS_CLIENT_SECRET": value})
            self.assertIn("client_secret=" + json.dumps(value), target.read_text())
            if os.name != "nt":
                self.assertEqual(target.stat().st_mode & 0o077, 0)


class IntegrityTests(unittest.TestCase):
    def exercise(self, corruption):
        with tempfile.TemporaryDirectory() as directory:
            prebuilt = Path(directory) / "prebuilt"
            addon = Path(directory) / "addon"
            prebuilt.mkdir()
            values = {name: b"synthetic reviewed runtime" for name in stage_eos.FILES["linux"]}
            manifest = {
                "platform": "linux-x86_64",
                "native_source_sha256": stage_eos.source_hash(),
                "godot_cpp_commit": build_eos.GODOT_CPP_COMMIT,
                "eos_sdk_version": build_eos.SDK_VERSION,
                "sha256": {name: hashlib.sha256(value).hexdigest() for name, value in values.items()},
            }
            if corruption == "stale":
                manifest["native_source_sha256"] = "outdated source"
            if corruption == "modified":
                values[next(iter(values))] = b"changed bytes"
            if corruption == "traversal":
                values["../outside.dll"] = b"unexpected entry"
            (prebuilt / "linux.json").write_text(json.dumps(manifest))
            with zipfile.ZipFile(prebuilt / "linux.zip", "w") as zipped:
                for name, value in values.items():
                    zipped.writestr(name, value)
            with patch.object(stage_eos, "PREBUILT", prebuilt), patch.object(stage_eos, "ADDON", addon):
                with self.assertRaises(SystemExit):
                    stage_eos.stage("linux")
            self.assertFalse(addon.exists(), "Rejected input must not stage any runtime files")
            self.assertFalse((Path(directory) / "outside.dll").exists())

    def test_stale_native_source_rejected(self):
        self.exercise("stale")

    def test_modified_runtime_rejected(self):
        self.exercise("modified")

    def test_unexpected_archive_path_rejected(self):
        self.exercise("traversal")


if __name__ == "__main__":
    unittest.main()
