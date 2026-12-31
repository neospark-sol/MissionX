#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Tests/AwayTests.swift Sources/AwayQueue.swift -o build/AwayTests
./build/AwayTests
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Tests/MacHealthTests.swift Sources/MacHealth.swift -o build/HealthTests
./build/HealthTests
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Tests/OfficeInboxTests.swift Sources/AwayQueue.swift Sources/Office{App,Documents,Guides,Inbox}.swift -o build/OfficeInboxTests
./build/OfficeInboxTests
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Tests/VitalsTests.swift Sources/MacVitals.swift -o build/VitalsTests
./build/VitalsTests
