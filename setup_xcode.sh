#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v xcodebuild >/dev/null 2>&1 || ! xcodebuild -version >/dev/null 2>&1; then
  echo "Xcode is not installed yet. Install Xcode from the Mac App Store first, then re-run ./setup_xcode.sh"
  exit 1
fi

XCODEGEN_BIN=""
if command -v xcodegen >/dev/null 2>&1; then
  XCODEGEN_BIN="$(command -v xcodegen)"
elif [ -x ".tools/xcodegen/bin/xcodegen" ]; then
  XCODEGEN_BIN=".tools/xcodegen/bin/xcodegen"
elif command -v brew >/dev/null 2>&1; then
  echo "Installing xcodegen via Homebrew..."
  brew install xcodegen
  XCODEGEN_BIN="$(command -v xcodegen)"
else
  echo "xcodegen not found in PATH or .tools/xcodegen/bin/xcodegen."
  exit 1
fi

"$XCODEGEN_BIN" generate
echo "Generated Sightline.xcodeproj! Open it with: open Sightline.xcodeproj"
