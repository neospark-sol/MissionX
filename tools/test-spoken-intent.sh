#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
say -v Samantha -r 155 -o build/teams-command.aiff 'Open Microsoft Teams.'
swiftc -swift-version 5 -parse-as-library -D VOICE_TESTING Sources/{VoiceInput,VoiceIntent,AssistantRoute,WindowCommand,WebRequest,AppLink,LunaGuide,AppleModel,AppLibrary,MacAppGuides,ProductivityGuides}.swift Tests/SpokenIntentProbe.swift -o build/SpokenIntentProbe
./build/SpokenIntentProbe build/teams-command.aiff
