#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build="$PWD/.build/windows-check"
fixture="$build/Fixture.app/Contents"
mkdir -p "$fixture/MacOS"
cat > "$fixture/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.chatfold.WindowFixture</string>
<key>CFBundleExecutable</key><string>Fixture</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
flags=(-parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos14.0")
xcrun swiftc "${flags[@]}" Tools/WindowFixture.swift -o "$fixture/MacOS/Fixture"
xcrun swiftc "${flags[@]}" Sources/ChatFold/{Core,Windows,System,Interface}/*.swift \
  Tools/WindowChecks.swift Tools/RailChecks.swift Tools/AutoDockChecks.swift \
  Tools/LogoutChecks.swift Tools/CheckLoop.swift -o "$build/WindowChecks"
"$build/WindowChecks" "$fixture/MacOS/Fixture"
