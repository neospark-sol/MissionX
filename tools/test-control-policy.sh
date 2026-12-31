#!/bin/zsh
# What a chat may do in an app it controls: at once, after Press once at the Mac, or never. Pure checks, nothing is pressed.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{ScreenPolicy,CommandIndex,ControlPolicy,ControlRequest}.swift Tests/ControlStubs.swift Tests/ControlPolicyTests.swift -o build/ControlPolicyTests
./build/ControlPolicyTests
