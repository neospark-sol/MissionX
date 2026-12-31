#!/bin/zsh
# Reading "go to a place inside an app": the link patterns, My Places and the request. Nothing is opened.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{AppLink,WebRequest}.swift Tests/AppLinkTests.swift -o build/AppLinkTests
./build/AppLinkTests
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{AppLibrary,MacAppGuides,ProductivityGuides,LunaGuide,AppleModel,AssistantRoute,WindowCommand,VoiceIntent,WebRequest,AppLink,WebAssist}.swift Tests/AppPlaceRouteTests.swift -o build/AppPlaceRouteTests
./build/AppPlaceRouteTests
