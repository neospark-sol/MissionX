#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{AppLibrary,MacAppGuides,ProductivityGuides,LunaGuide,AppleModel,AssistantRoute,WindowCommand,VoiceIntent,WebRequest,AppLink,ScreenPolicy}.swift Tests/ModelChoiceTests.swift -o build/ModelChoiceTests
./build/ModelChoiceTests
