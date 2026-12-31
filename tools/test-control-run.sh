#!/bin/zsh
# One App Control run: its looks, its steps, approval at the Mac and how it ends, and the record it leaves.
# The record is written to a temporary folder.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{ScreenPolicy,CommandIndex,ControlPolicy,ControlRun,ControlRecord,UnlockGate}.swift Tests/ControlStubs.swift Tests/ControlRunTests.swift -o build/ControlRunTests
./build/ControlRunTests
