#!/bin/zsh
# Regenerates the contract codecs and models from the C# contract records, the
# core's CrestCore.Contracts namespace:
#   - the core's codec, CrestCore/src/CrestCore.Native/Generated/ContractCodec.g.cs
#   - the Swift models and codec in CrestShared/Infrastructure/Core/Generated
#   - the C tags and the C++ engine codec, crest_contracts.h and
#     crest_engine_contract.h in CrestContracts/include
#   - the desktop interface's models and codec,
#     CrestDesktop/ui/packages/contracts/src/contracts.generated.ts
#
# Usage: generate-contracts.sh [--check] [--root PATH] [--catalog PATH]
#   --check    verify that the files are current without writing anything
#   --root     the checkout to read and write, this one by default
#   --catalog  the string catalog, the root's Localizable.xcstrings by default
set -euo pipefail

repository_root="${0:A:h:h:h}"

# dotnet picks its SDK from the global.json above its working directory, so it
# runs in CrestCore. The generator runs in the caller's directory, where the
# caller's relative paths start; MSBuild reads a % there as an escape. A --root
# of the caller's comes later and wins.
export RunWorkingDirectory="${PWD//\%/%25}"
cd "$repository_root/CrestCore"
dotnet run --project tools/CrestCore.Generator -- --root "$repository_root" "$@"
