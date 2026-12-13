#!/bin/zsh
set -euo pipefail

script_repository_root="${0:A:h:h}"
repository_root="${CREST_PERIPHERY_REPOSITORY_ROOT:-$script_repository_root}"
periphery="${CREST_PERIPHERY:-}"

if [[ -z "$periphery" ]]; then
  periphery="$(command -v periphery || true)"
fi

if [[ -z "$periphery" || ! -x "$periphery" ]]; then
  print -u2 "Periphery is not installed. Install it with:"
  print -u2 "  brew install periphery"
  print -u2 "This audit produces evidence for review; it never authorizes automatic deletion."
  exit 69
fi

project="$repository_root/Crest.xcodeproj"
[[ -d "$project" ]] \
  || { print -u2 "error: Crest.xcodeproj is missing; run XcodeGen first."; exit 2; }

print "Review Periphery findings before deleting code."
print "Confirm references, builds, and tests before removing declarations; dynamic WebKit and AppKit entry points need manual review."
print "Release excludes tests and may flag declarations used only by tests. Compare with Debug."
print "Each build uses its own temporary directory, which is removed before the next."

lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
derived_data=""

# macOS registers every app a build produces, so each is unregistered before its
# files go. An app that was never registered is not an error.
remove_derived_data() {
  [[ -n "$derived_data" ]] || return 0
  find "$derived_data" -type d -name "*.app" -prune \
    -exec "$lsregister" -u {} ";" >/dev/null 2>&1 || true
  rm -rf "$derived_data"
  derived_data=""
}

trap remove_derived_data EXIT
trap "exit 129" HUP
trap "exit 130" INT
trap "exit 143" TERM

# The Chromium product's callers count as uses only when its scheme is scanned
# too; the Crest scheme alone builds the WebKit app.
typeset -a schemes=(Crest CrestChromiumUIProduct CrestMobile)
typeset -a configurations=(Debug Release)

for scheme in "${schemes[@]}"; do
  if [[ "$scheme" == "CrestMobile" ]]; then
    destination="generic/platform=iOS Simulator"
  else
    destination="platform=macOS,arch=arm64"
  fi

  for configuration in "${configurations[@]}"; do
    print "Auditing $scheme ($configuration)..."

    # The tests use @testable imports. Release builds omit test support.
    build_action="build-for-testing"
    typeset -a scan_arguments=()
    if [[ "$configuration" == "Release" ]]; then
      build_action="build"
      scan_arguments=(--exclude-tests)
    fi

    # Periphery names its own build cache after the project, so another checkout
    # or project called Crest can share it. Building here keeps the index to
    # this checkout's sources.
    derived_data="$(mktemp -d "${${TMPDIR:-/tmp}%/}/crest-periphery.XXXXXX")"
    xcodebuild "$build_action" \
      -project "$project" \
      -scheme "$scheme" \
      -configuration "$configuration" \
      -destination "$destination" \
      -derivedDataPath "$derived_data" \
      -quiet \
      CODE_SIGNING_ALLOWED=NO \
      DEBUG_INFORMATION_FORMAT=dwarf \
      COMPILER_INDEX_STORE_ENABLE=YES \
      INDEX_ENABLE_DATA_STORE=YES

    "$periphery" scan \
      --project "$project" \
      --schemes "$scheme" \
      --format xcode \
      --skip-build \
      --index-store-path "$derived_data/Index.noindex/DataStore" \
      --retain-objc-accessible \
      --retain-codable-properties \
      "${scan_arguments[@]}"

    remove_derived_data
  done
done

print "Completed the Crest Periphery evidence matrix."
