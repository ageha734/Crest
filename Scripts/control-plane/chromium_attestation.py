#!/usr/bin/env python3
"""Verify that a Chromium engine came from its trusted host build workflow."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess

import chromium_engine


TRUSTED_WORKFLOWS = {
    chromium_engine.MAC: "chromium-engine.yml",
    "win-x64": "windows-engine.yml",
}


def sha256(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def provenance_matches(provenance: dict, archive: Path, digest: str, source_digest: str,
                       host: str, key: str) -> bool:
    """Whether authenticated provenance carries every engine identity binding."""
    expected = {
        "schemaVersion": 1,
        "host": host,
        "engineKey": key,
        "archiveName": archive.name,
        "archiveSHA256": digest,
        "sourceCommit": source_digest,
    }
    return all(provenance.get(name) == value for name, value in expected.items())


def verify_archive(archive: Path, provenance_path: Path, repository: str, release_source: str,
                   host: str = chromium_engine.MAC, repo: Path | None = None) -> None:
    """Require GitHub attestations for the archive and its complete engine identity."""
    archive = archive.resolve()
    provenance_path = provenance_path.resolve()
    repo = (repo or Path(__file__).resolve().parents[2]).resolve()
    if not archive.is_file():
        raise ValueError(f"Chromium engine archive is missing: {archive}")
    if not provenance_path.is_file():
        raise ValueError(f"Chromium engine provenance is missing: {provenance_path}")
    if not re.fullmatch(r"[0-9a-f]{40}", release_source):
        raise ValueError("The Chromium engine release source must be a full Git SHA")
    if host not in TRUSTED_WORKFLOWS:
        raise ValueError(f"No trusted Chromium engine workflow is defined for {host}")
    try:
        provenance = json.loads(provenance_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise ValueError("The Chromium engine provenance is invalid") from error
    source_digest = provenance.get("sourceCommit")
    if not isinstance(source_digest, str) or not re.fullmatch(r"[0-9a-f]{40}", source_digest):
        raise ValueError("The Chromium engine provenance has no full source commit")
    ancestry = subprocess.run(
        ["git", "-C", repo, "merge-base", "--is-ancestor", source_digest, release_source],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if ancestry.returncode:
        raise ValueError("The Chromium engine was not built from the release source's reviewed history")
    workflow_path = f".github/workflows/{TRUSTED_WORKFLOWS[host]}"
    trust_paths = [
        workflow_path,
        "Scripts/control-plane/chromium_attestation.py",
        "Scripts/control-plane/chromium_engine.py",
        "Scripts/control-plane/publish-chromium-engine.py",
    ]
    policy = subprocess.run(
        ["git", "-C", repo, "diff", "--quiet", source_digest, release_source, "--", *trust_paths],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if policy.returncode:
        raise ValueError("The Chromium engine build used a different attestation policy than this release")

    key = chromium_engine.engine_key(repo, host)
    expected_name = chromium_engine.asset_name(key, host)
    if archive.name != expected_name:
        raise ValueError(f"Expected Chromium engine archive {expected_name}, found {archive.name}")
    if provenance_path.name != f"{expected_name}.json":
        raise ValueError(f"Expected Chromium engine provenance {expected_name}.json, found {provenance_path.name}")
    digest = sha256(archive)
    workflow = f"{repository}/{workflow_path}"
    command = ["--repo", repository, "--signer-workflow", workflow, "--source-digest", source_digest]
    for subject in (archive, provenance_path):
        result = subprocess.run(["gh", "attestation", "verify", subject, *command],
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if result.returncode:
            raise ValueError(f"The Chromium engine {subject.name} has no trusted build attestation")
    if not provenance_matches(provenance, archive, digest, source_digest, host, key):
        raise ValueError("The Chromium engine provenance does not match its host, key, source, and archive digest")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("provenance", type=Path)
    parser.add_argument("--repository", required=True)
    parser.add_argument("--release-source", required=True)
    parser.add_argument("--host", choices=sorted(TRUSTED_WORKFLOWS), default=chromium_engine.MAC)
    args = parser.parse_args()
    try:
        verify_archive(args.archive, args.provenance, args.repository, args.release_source, args.host)
    except (OSError, ValueError) as error:
        raise SystemExit(str(error)) from None


if __name__ == "__main__":
    main()
