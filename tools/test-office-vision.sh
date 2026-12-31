#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
root="${MISSIONX_TEST_DIR:-build/office-vision-tests}"
mkdir -p "$root"
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/OfficeVision.swift Tests/OfficeVisionTests.swift -o "$root/OfficeVisionTests"
"$root/OfficeVisionTests"
