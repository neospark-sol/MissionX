#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{AppLibrary,MacAppGuides,ProductivityGuides,LunaGuide,AppleModel,ScreenPolicy,CommandIndex,CommandChain}.swift Tests/CommandFixtures.swift Tests/CommandChainTests.swift -o build/CommandChainTests
./build/CommandChainTests
