#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -o build/Tests Tests/main.swift Sources/WindowMatching.swift Sources/Settings.swift Sources/WindowLayout.swift Sources/WorkSearch.swift Sources/Downloads.swift Sources/WindowCommand.swift Sources/AssistantRoute.swift Sources/WebRequest.swift Sources/AppLink.swift
swiftc -swift-version 5 -o build/WorkspaceTests Tests/WorkspaceTests.swift Sources/WorkspaceLayout.swift
./build/WorkspaceTests
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Tests/SetTests.swift Sources/WindowSets.swift Sources/WorkspaceLayout.swift Sources/Desktops.swift -o build/SetTests
./build/SetTests
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Tests/SlideTests.swift Sources/SlideDeck.swift -o build/SlideTests
./build/SlideTests
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library -D VOICE_TESTING Tests/VoiceRecoveryTests.swift Sources/VoiceInput.swift -o build/VoiceRecoveryTests
./build/VoiceRecoveryTests
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Tests/BridgeTests.swift Sources/RemoteBridge.swift -o build/BridgeTests
./build/BridgeTests
exec ./build/Tests
