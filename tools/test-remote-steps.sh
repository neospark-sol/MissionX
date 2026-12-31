#!/bin/zsh
# The gate, the prepared steps and the chain runner together: one connected app at a time, the button a chat
# was told about, Stop, slow scans and what the activity list says. Stand-ins replace the Mac itself, so
# nothing is shown, pressed or opened, and the real unlock file is never read.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{UnlockGate,RemoteGate,RemoteAdvanced,ChainRunner,ActivityLog,CommandIndex,CommandChain,ScreenPolicy,WebRequest,AppLink,AwayQueue}.swift Tests/RemoteStepStubs.swift Tests/RemoteStepTests.swift -o build/RemoteStepTests
./build/RemoteStepTests
