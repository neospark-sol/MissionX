#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{AppLibrary,MacAppGuides,ProductivityGuides,AppHelp,LunaGuide,AppleModel,ActivityLog,AwayQueue}.swift Tests/VoiceToolsTests.swift -o build/VoiceToolsTests
./build/VoiceToolsTests
