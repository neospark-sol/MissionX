#!/bin/zsh
# Local, native architecture by default. Set UNIVERSAL=1 for Apple Silicon and Intel.
set -euo pipefail
cd "$(dirname "$0")"
app=build/MissionX.app
mkdir -p build
stage=$(mktemp -d "$PWD/build/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
bundle=$stage/MissionX.app/Contents
mkdir -p "$bundle"/{MacOS,Resources}
cp Info.plist "$bundle/"
if [[ -n "${MISSIONX_BUNDLE_ID:-}" ]]; then
  [[ "$MISSIONX_BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || { echo "Invalid bundle identifier" >&2; exit 1; }
  plutil -replace CFBundleIdentifier -string "$MISSIONX_BUNDLE_ID" "$bundle/Info.plist"
fi
cp LICENSE* "$bundle/Resources/"
swift tools/Icon.swift "$stage"
iconutil -c icns "$stage/AppIcon.iconset" -o "$bundle/Resources/AppIcon.icns"
archs=($(uname -m))
if [[ "${UNIVERSAL:-0}" == 1 ]]; then archs=(arm64 x86_64); fi
for cpu in $archs; do
  swiftc -O -swift-version 5 -target "$cpu-apple-macos14.0" Sources/*.swift -o "$stage/MissionX-$cpu"
done
lipo -create "$stage"/MissionX-* -output "$bundle/MacOS/MissionX"
codesign --force --options runtime --entitlements MissionX.entitlements --sign "${SIGN_IDENTITY:--}" "$stage/MissionX.app"
codesign --verify --strict --verbose=2 "$stage/MissionX.app"
rm -rf "$app"
mv "$stage/MissionX.app" "$app"
echo "Built $PWD/$app"
