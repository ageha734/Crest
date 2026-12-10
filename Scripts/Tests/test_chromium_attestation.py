"""Protect the independent trust boundary for published Chromium engines."""

import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "control-plane"))
import chromium_attestation  # noqa: E402


class ChromiumAttestationTests(unittest.TestCase):
    def setUp(self):
        self.key = "a" * 64
        self.source = "b" * 40
        self.archive = Path(f"Crest-Chromium-Engine-{self.key[:16]}-universal.zip")
        self.digest = hashlib.sha256(b"trusted engine").hexdigest()
        self.provenance = {
            "schemaVersion": 1,
            "host": "mac-arm64",
            "engineKey": self.key,
            "archiveName": self.archive.name,
            "archiveSHA256": self.digest,
            "sourceCommit": self.source,
        }

    def test_provenance_binds_every_engine_identity(self):
        self.assertTrue(chromium_attestation.provenance_matches(
            self.provenance, self.archive, self.digest, self.source, "mac-arm64", self.key))
        for name, value in self.provenance.items():
            provenance = self.provenance | {name: f"other-{value}"}
            with self.subTest(provenance=provenance):
                self.assertFalse(chromium_attestation.provenance_matches(
                    provenance, self.archive, self.digest, self.source, "mac-arm64", self.key))

    def test_verifier_attests_archive_and_provenance(self):
        with tempfile.TemporaryDirectory() as temporary:
            archive = Path(temporary) / self.archive
            archive.write_bytes(b"trusted engine")
            provenance = archive.with_suffix(archive.suffix + ".json")
            provenance.write_text(json.dumps(self.provenance), encoding="utf-8")
            response = mock.Mock(returncode=0)
            release_source = "c" * 40
            with mock.patch.object(chromium_attestation.chromium_engine, "engine_key", return_value=self.key), \
                    mock.patch.object(chromium_attestation.subprocess, "run", return_value=response) as run:
                chromium_attestation.verify_archive(
                    archive, provenance, "crest-browser/Crest", release_source, repo=Path(temporary))
            self.assertEqual(run.call_args_list[0].args[0][-2:], [self.source, release_source])
            self.assertIn("Scripts/control-plane/chromium_attestation.py", run.call_args_list[1].args[0])
            attestation_calls = run.call_args_list[2:]
            self.assertEqual(len(attestation_calls), 2)
            for call in attestation_calls:
                command = call.args[0]
                self.assertEqual(command[command.index("--signer-workflow") + 1],
                                 "crest-browser/Crest/.github/workflows/chromium-engine.yml")
                self.assertEqual(command[command.index("--source-digest") + 1], self.source)

    def test_verifier_rejects_an_unmerged_build(self):
        with tempfile.TemporaryDirectory() as temporary:
            archive = Path(temporary) / self.archive
            archive.write_bytes(b"trusted engine")
            provenance = archive.with_suffix(archive.suffix + ".json")
            provenance.write_text(json.dumps(self.provenance), encoding="utf-8")
            with mock.patch.object(chromium_attestation.subprocess, "run",
                                   return_value=mock.Mock(returncode=1)):
                with self.assertRaisesRegex(ValueError, "reviewed history"):
                    chromium_attestation.verify_archive(
                        archive, provenance, "crest-browser/Crest", "c" * 40, repo=Path(temporary))

    def test_verifier_rejects_an_obsolete_policy(self):
        with tempfile.TemporaryDirectory() as temporary:
            archive = Path(temporary) / self.archive
            archive.write_bytes(b"trusted engine")
            provenance = archive.with_suffix(archive.suffix + ".json")
            provenance.write_text(json.dumps(self.provenance), encoding="utf-8")
            results = [mock.Mock(returncode=0), mock.Mock(returncode=1)]
            with mock.patch.object(chromium_attestation.subprocess, "run", side_effect=results):
                with self.assertRaisesRegex(ValueError, "different attestation policy"):
                    chromium_attestation.verify_archive(
                        archive, provenance, "crest-browser/Crest", "c" * 40, repo=Path(temporary))


if __name__ == "__main__":
    unittest.main()
