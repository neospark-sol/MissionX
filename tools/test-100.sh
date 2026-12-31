#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/MissionX-Synthetic.XXXXXXXX")
trap 'rm -f "$scratch/Test100"; rmdir "$scratch"' EXIT
swiftc -swift-version 5 -warnings-as-errors -Wwarning DeprecatedDeclaration -parse-as-library -o "$scratch/Test100" \
  Tests/Synthetic{100,Layouts,Routes,Search,Spotlight,Voice}.swift \
  Sources/{AssistantRoute,WindowCommand,WebRequest,AppLink,WorkspaceLayout,WindowLayout,WindowMatching,WorkSearch,Downloads}.swift
"$scratch/Test100" "$scratch"
