#!/bin/zsh
# A report on 88 labelled spoken requests, not a pass or fail gate. No actions are executed.
# With no options it uses the model MissionX would use by default on this Mac.
#   --provider local|luna|apple|jev   the model to ask
#   --provider none                   plain-code rules only, no model
#   --url http://127.0.0.1:8080/v1    local server address, with --provider local
#   --model NAME                      local model name, with --provider local
#   --set tuning|heldout              one set only
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{AppLibrary,MacAppGuides,ProductivityGuides,LunaGuide,AppleModel,AssistantRoute,WindowCommand,VoiceIntent,WebRequest,AppLink}.swift Tests/VoiceIntentBenchmark.swift -o build/VoiceIntentBenchmark
./build/VoiceIntentBenchmark "$@"
