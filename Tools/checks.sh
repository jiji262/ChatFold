#!/bin/bash
set -euo pipefail
shopt -s nullglob
cd "$(dirname "$0")/.."
mkdir -p .build/checks
inputs=(Sources/ChatFold/Core/*.swift Tests/*.swift)
flags=(-D STANDALONE)
if [[ "${1:-}" = core ]]; then
  flags+=(-D CORE_ONLY)
else
  inputs+=(Sources/ChatFold/Windows/*.swift Sources/ChatFold/System/*.swift Sources/ChatFold/Interface/*.swift)
fi
xcrun swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
  "${flags[@]}" "${inputs[@]}" -o .build/checks/ChatFoldChecks
.build/checks/ChatFoldChecks
