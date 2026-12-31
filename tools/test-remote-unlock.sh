#!/bin/zsh
# Unlocking the advanced tools from a chat: the two values, the clock rules, the lock-out and the private file.
# A made-up word is used. The real file is never read.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{UnlockGate,ActivityLog}.swift Tests/RemoteUnlockTests.swift -o build/RemoteUnlockTests
./build/RemoteUnlockTests
