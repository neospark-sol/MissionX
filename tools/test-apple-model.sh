#!/bin/zsh
# A report on Apple's real on-device model, not a pass or fail gate. No actions are executed.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{AppLibrary,MacAppGuides,ProductivityGuides,LunaGuide,AppleModel,AssistantRoute,WindowCommand,VoiceIntent,WebRequest,AppLink,ScreenPolicy}.swift Tests/AppleModelProbe.swift -o build/AppleModelProbe
./build/AppleModelProbe
