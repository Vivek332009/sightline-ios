#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "=== 1/4: VivekcamCore Unit Tests ==="
swift test --package-path Packages/VivekcamCore

echo ""
echo "=== 2/4: VivekcamCore Thread Sanitizer (Concurrency & Data-Race Check) ==="
swift test --package-path Packages/VivekcamCore --sanitize=thread

echo ""
echo "=== 3/4: Xcode Static Analyzer & Strict Swift 6 Build ==="
xcodebuild -project Sightline.xcodeproj -scheme Sightline \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO \
  analyze build | tail -n 20

echo ""
echo "=== 4/4: Optional Linters ==="
if command -v swiftlint >/dev/null 2>&1; then
  swiftlint lint --config .swiftlint.yml
else
  echo "swiftlint not installed locally (runs automatically on GitHub Actions)."
fi

if command -v periphery >/dev/null 2>&1; then
  periphery scan --project Sightline.xcodeproj --schemes Sightline
else
  echo "periphery not installed locally (optional dead-code scanner)."
fi

echo ""
echo "✅ Full Sightline health check complete!"
