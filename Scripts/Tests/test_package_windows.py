#!/usr/bin/env python3
"""Protect the Windows handoff between the unsigned builder and signer."""

from __future__ import annotations

import importlib.util
import json
import pathlib
import sys
import tempfile
import unittest


REPOSITORY_ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPOSITORY_ROOT / "Scripts"))
SPECIFICATION = importlib.util.spec_from_file_location(
    "package_windows", REPOSITORY_ROOT / "Scripts/package-windows.py"
)
package_windows = importlib.util.module_from_spec(SPECIFICATION)
SPECIFICATION.loader.exec_module(package_windows)


class StagedProductsTests(unittest.TestCase):
    def stage(self, root: pathlib.Path, settings: dict) -> pathlib.Path:
        staged = root / "Application"
        files = [
            *package_windows.REQUIRED_ENGINE_FILES,
            package_windows.SNAPSHOTS[0],
            "123.0.0.0.manifest",
            "CrestCore.Native.dll",
            "interface/index.html",
            "locales/en-US.pak",
            *(f"licenses/{name}" for name in package_windows.LICENSES),
        ]
        for name in files:
            path = staged / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"fixture")
        (staged / "update.json").write_text(json.dumps(settings), encoding="utf-8")
        return staged

    def test_signer_accepts_only_the_requested_release_identity(self) -> None:
        expected = package_windows.update_settings(
            "0.10.9", 109, "development", package_windows.RELEASE_FEED_BASE, package_windows.RELEASE_PUBLIC_KEY
        )
        with tempfile.TemporaryDirectory() as directory:
            staged = self.stage(pathlib.Path(directory), expected)
            package_windows.validate_staged(staged, expected)
            with self.assertRaises(package_windows.PackagingError):
                package_windows.validate_staged(staged, expected | {"build": 110})


if __name__ == "__main__":
    unittest.main()
