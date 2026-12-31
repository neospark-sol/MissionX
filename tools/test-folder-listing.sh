#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library Sources/{Downloads,FolderListing}.swift Tests/FolderListingTests.swift -o build/FolderListingTests
./build/FolderListingTests
