#!/bin/zsh
set -euo pipefail

repository_root="${1:-${0:A:h:h}}"

if [[ ! -d "$repository_root" ]]; then
  print -u2 "Cache-hygiene root does not exist: $repository_root"
  exit 1
fi
repository_root="${repository_root:A}"
cd "$repository_root"

# The debug symbols NativeAOT leaves beside the core library it links, in the
# ignored folders mac_core.py and `dotnet publish -c Release` build into.
is_core_debug_symbols() {
  [[ -d "$1" && ! -L "$1" ]] || return 1
  case "$1" in
    CrestCore/artifacts/mac-core/publish-osx-(arm64|x64)/CrestCore.Native.dylib.dSYM) ;;
    CrestCore/artifacts/mac-core/intermediates/bin/CrestCore.Native/release_osx-(arm64|x64)/native/CrestCore.Native.dylib.dSYM) ;;
    CrestCore/src/CrestCore.Native/bin/Release/net<->.<->/(osx-arm64|osx-x64|ios-arm64|iossimulator-arm64)/native/CrestCore.Native.dylib.dSYM) ;;
    *) return 1 ;;
  esac
}

# Whether a linked git worktree below the root holds the path. Its `.git` is a
# file naming its entry in the repository's `worktrees` folder.
is_in_nested_worktree() {
  local directory="${1:h}"
  while [[ "$directory" != . ]]; do
    if [[ -f "$directory/.git" && "$(<"$directory/.git")" == "gitdir: "*/worktrees/* ]]; then
      return 0
    fi
    directory="${directory:h}"
  done
  return 1
}

generated_paths=()
generated_directories=(
  DerivedData
  build
  .build
  .swiftpm
)

for generated_directory in "${generated_directories[@]}"; do
  candidate="$repository_root/$generated_directory"
  if [[ -e "$candidate" ]]; then
    generated_paths+=("$candidate")
  fi
done

while IFS= read -r generated_file; do
  generated_file="${generated_file#./}"
  if is_core_debug_symbols "$generated_file" || is_in_nested_worktree "$generated_file"; then
    continue
  fi
  generated_paths+=("$repository_root/$generated_file")
done < <(
  find . \
    -path ./.git -prune -o \
    \( \
      -name '*.xcresult' -o \
      -name '*.xctestproducts' -o \
      -name '*.xcarchive' -o \
      -name '*.ipa' -o \
      -name '*.dSYM' -o \
      -name '*.dSYM.zip' \
    \) -print
)

if (( ${#generated_paths[@]} > 0 )); then
  print -u2 "Repository-owned Xcode/Swift build artifacts must be removed before handoff:"
  printf '  %s\n' "${generated_paths[@]}" >&2
  exit 1
fi

print "Build-cache hygiene validation passed."
