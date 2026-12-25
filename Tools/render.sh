#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/previews
xcrun swiftc -parse-as-library -swift-version 5 -D STANDALONE -target "$(uname -m)-apple-macos14.0" \
  Tests/FixtureWindow.swift \
  Sources/ChatFold/{Core,System,Windows,Interface}/*.swift Tools/RenderChecks.swift Tools/InteractionChecks.swift \
  Tools/AccountListChecks.swift Tools/CheckLoop.swift \
  -o .build/previews/RenderChecks
.build/previews/RenderChecks
