#!/bin/zsh
# Build disposable windows and a read-only-by-default test probe. No auto-launch.
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/WindowFixture.app
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.missionx.MissionXFixture</string>
<key>CFBundleName</key><string>WindowFixture</string>
<key>CFBundleExecutable</key><string>WindowFixture</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
swiftc Tests/WindowFixture.swift -o "$app/Contents/MacOS/WindowFixture"
codesign --force --sign - "$app"
swiftc -parse-as-library Tests/FixtureProbe.swift Sources/{WindowIndex,AX,WindowMatching,MissionControl,Desktops}.swift -o build/FixtureProbe
