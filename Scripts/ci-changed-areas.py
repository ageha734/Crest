#!/usr/bin/env python3
"""Map changed paths to app builds and to the products that ship them."""

from __future__ import annotations

import argparse
from pathlib import PurePosixPath
import os
import subprocess
import sys


PLATFORMS = frozenset(("mac", "ios", "desktop"))
APPLE = frozenset(("mac", "ios"))
MAC = frozenset(("mac",))
IOS = frozenset(("ios",))
DESKTOP = frozenset(("desktop",))
CHROMIUM = MAC | DESKTOP

# Keep these in sync with the imports in CrestDesktop/ui/app and the font
# license Vite emits. Asset-catalog metadata is only used by the Apple builds.
DESKTOP_RESOURCE_INPUTS = {
    "Fonts/AlloVariable.ttf",
    "Fonts/AlloVariable-OFL.txt",
    "AppIconPreviews.xcassets/CrestDockDark.imageset/icon.png",
    "AppIconPreviews.xcassets/CrestDockLight.imageset/icon.png",
    "AppIconPreviews.xcassets/CrestPreview.imageset/icon.png",
    "HeraldicArtworkCredits.txt",
}
DESKTOP_RESOURCE_GLOBS = {
    "CrestHeraldry.xcassets": "charge.svg",
    "SearchProviderLogos.xcassets": "*@2x.png",
    "GettingStartedLogos.xcassets": "*.svg",
}
PEEK_SAMPLE = "CrestMac/Features/TransientBrowsing/Models/PeekSample.html"

# These files ride along with app changes. The builds regenerate the Xcode
# project, compute their version and take release copy from the catalog.
METADATA = ("Crest.xcodeproj/", "Documentation/ReleaseNotes/", "Config/Version.xcconfig")

# Shared checks run even when no app build is selected. A workflow change
# validates its affected builds but does not by itself ship an update.
CI_ONLY = (
    (DESKTOP, (".github/workflows/windows-",)),
    (DESKTOP, ("Scripts/windows_update_feed.py",)),
    (MAC, (".github/workflows/chromium", ".github/workflows/macos-15-smoke.yml",
           ".github/workflows/experimental-release.yml")),
    (PLATFORMS, (".github/workflows/ci.yml", ".github/workflows/fork-validation.yml", ".github/workflows/release",
                 ".github/workflows/content-filter.yml", "Scripts/ci-changed-areas.py")),
)

# More specific paths precede their parent directories.
PRODUCTS = (
    (DESKTOP, ("CrestDesktop/", "CrestEngines/Chromium/Layers/", "CrestEngines/Chromium/Hosts/",
               ".github/actions/package-windows/", "Scripts/package-windows.py",
               "Scripts/smoke-windows.mjs")),
    (MAC, ("CrestMac/", "CrestEngines/Chromium/Apple/", "CrestEngines/Chromium/Composition/",
           "CrestDockTilePlugin/", "CrestAgents/", "CrestAgentHelper/",
           "CrestNative/Apple/Composition/MacCloudReview.entitlements",
           "Config/DeveloperIDExportOptions.plist", "Scripts/control-plane/mac_core.py")),
    (IOS, ("CrestMobile/", "CrestShareExtension/", "ci_scripts/",
           "CrestNative/Apple/Composition/MobileCloudReview.entitlements",
           "Config/AppStoreSigning.xcconfig", "Config/AppStoreExportOptions.plist")),
    (CHROMIUM, ("CrestEngines/", "Scripts/control-plane/prepare-chromium.py",
                "Scripts/control-plane/apply-chromium-host.py", "Scripts/control-plane/configure-chromium.py",
                "Scripts/control-plane/build-chromium-baseline.py", "Scripts/control-plane/chromium_engine.py",
                "Scripts/control-plane/chromium_host.py", "Scripts/control-plane/chromium_artifact.py",
                "Scripts/control-plane/chromium_attestation.py",
                "Scripts/control-plane/publish-chromium-engine.py")),
    (APPLE, ("CrestShared/", "CrestNative/", "project.yml", "Scripts/bootstrap.sh",
             "Scripts/control-plane/build-apple-core.py", "Scripts/control-plane/package-apple-core.py",
             ".github/actions/prepare-apple-build/")),
)

TESTS = (
    (MAC, ("CrestTests/",)),
    (IOS, ("CrestMobileTests/",)),
    (DESKTOP, ("CrestDesktop/comparison/", "CrestDesktop/devhost/", "CrestDesktop/ui/app/tests/")),
    (PLATFORMS, ("CrestCore/tests/", "CrestContracts/tests/")),
    (APPLE, (".github/actions/check-sources/", ".swift-format", "Scripts/check-swift-format.sh",
             "Scripts/check-version.sh")),
)


def desktop_resource(path: str) -> bool:
    prefix = "CrestShared/Resources/"
    if not path.startswith(prefix):
        return False
    resource = path.removeprefix(prefix)
    if resource in DESKTOP_RESOURCE_INPUTS:
        return True
    parts = PurePosixPath(resource).parts
    return (
        len(parts) == 3
        and parts[0] in DESKTOP_RESOURCE_GLOBS
        and PurePosixPath(parts[-1]).match(DESKTOP_RESOURCE_GLOBS[parts[0]])
    )


def affected_platforms(paths: list[str] | None, *, release: bool = False) -> frozenset[str]:
    if paths is None:
        return PLATFORMS

    affected = set()
    for path in paths:
        if path == PEEK_SAMPLE:
            affected.update(CHROMIUM)
            continue
        if desktop_resource(path):
            affected.update(PLATFORMS)
            continue
        if path == "THIRD_PARTY_NOTICES.md":  # Installed by Scripts/package-windows.py.
            affected.update(DESKTOP)
            continue
        if path.startswith(METADATA) or path.startswith(("Documentation/", "HelpCenter/", ".agents/", ".claude/")):
            continue
        if path.endswith(".md") and not path.startswith(("CrestEngines/Chromium/Overlay/",
                                                          "CrestEngines/Chromium/Layers/",
                                                          "CrestEngines/Chromium/Patches/")):
            continue
        for platforms, prefixes in (*CI_ONLY, *TESTS):
            if path.startswith(prefixes):
                if not release:
                    affected.update(platforms)
                break
        else:
            for platforms, prefixes in PRODUCTS:
                if path.startswith(prefixes):
                    affected.update(platforms)
                    break
            else:
                if path.startswith((".github/", "Scripts/")) and not path.startswith("Scripts/control-plane/"):
                    continue
                if path not in (".gitignore", "Config/ArchitectureGuardrails.json", "Config/ThirdPartyDependencies.json"):
                    affected.update(PLATFORMS)
    return frozenset(affected)


def git(*arguments: str) -> str | None:
    result = subprocess.run(["git", *arguments], capture_output=True, encoding="utf-8", errors="surrogateescape")
    return result.stdout if result.returncode == 0 else None


def diff_paths(base: str, source: str = "HEAD") -> list[str] | None:
    # Report both paths of a move, so neither the old nor new owner is missed.
    result = git("diff", "--no-renames", "--name-only", "-z", base, source, "--")
    return result.rstrip("\0").split("\0") if result else ([] if result == "" else None)


def changed_paths() -> list[str] | None:
    event = os.environ.get("EVENT_NAME", "")
    if event == "pull_request":
        return diff_paths("HEAD^1")
    if event == "push":
        before = os.environ.get("BEFORE_SHA", "")
        if before.strip("0"):
            if git("cat-file", "-e", f"{before}^{{commit}}") is None:
                git("fetch", "--quiet", "--depth=1", "origin", before)
            return diff_paths(before)
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", help="diff from this revision instead of using the CI event")
    parser.add_argument("--release", action="store_true", help="select shipped changes rather than CI build changes")
    args = parser.parse_args()
    paths = diff_paths(args.base) if args.base else changed_paths()
    affected = affected_platforms(paths, release=args.release)
    for platform in ("mac", "ios", "desktop"):
        print(f"{platform}={str(platform in affected).lower()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
