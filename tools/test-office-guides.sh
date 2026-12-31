#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="${MISSIONX_TEST_DIR:-build/office-guides-tests}"
mkdir -p "$scratch"
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/OfficeApp.swift Sources/OfficeGuides.swift Tests/OfficeGuidesTests.swift -o "$scratch/OfficeGuidesTests"
"$scratch/OfficeGuidesTests"
