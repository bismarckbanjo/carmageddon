#!/bin/bash
# Builds "build/Midnight Getaway.app". Needs Godot with its macOS export templates.
set -euo pipefail
cd "$(dirname "$0")"
app="build/Midnight Getaway.app"
mkdir -p build
godot --headless --path midnight_getaway --export-release "macOS" "../$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
