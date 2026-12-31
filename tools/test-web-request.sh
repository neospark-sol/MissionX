#!/bin/zsh
# Reading "open a website, optionally search it" and building its address. Nothing is opened.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/WebRequest.swift Tests/WebRequestTests.swift -o build/WebRequestTests
./build/WebRequestTests
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{AppLibrary,MacAppGuides,ProductivityGuides,LunaGuide,AppleModel,AssistantRoute,WindowCommand,VoiceIntent,WebRequest,AppLink,WebAssist}.swift Tests/WebRouteTests.swift -o build/WebRouteTests
./build/WebRouteTests
