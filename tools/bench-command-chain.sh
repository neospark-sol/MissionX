#!/bin/zsh
# A report, not a pass or fail gate. Menus are hand-written fixtures and nothing is pressed.
# With no options it uses the model MissionX would use by default on this Mac.
#   --provider local|luna|apple|jev   the model to ask
#   --provider none                   plain code only, no model
#   --set tuning|heldout              one set only
#   --url http://127.0.0.1:8080/v1    local server address, with --provider local
#   --model NAME                      local model name, with --provider local
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{AppLibrary,MacAppGuides,ProductivityGuides,LunaGuide,AppleModel,ScreenPolicy,CommandIndex,CommandChain}.swift Tests/CommandFixtures.swift Tests/CommandChainBenchmark.swift -o build/CommandChainBenchmark
./build/CommandChainBenchmark "$@"
