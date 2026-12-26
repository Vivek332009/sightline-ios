# Contributing to Sightline

Thanks for helping improve **Sightline**!

## Prerequisites
- macOS with Xcode 16+ (iOS 18+ SDK)
- `xcodegen` (`brew install xcodegen`) if modifying `project.yml`

## Development Workflow
1. Regenerate the Xcode project after changing files or `project.yml`:
   ```bash
   ./setup_xcode.sh
   ```
2. Run the full verification gate (SwiftPM unit tests, Thread Sanitizer, Xcode static analyzer, and Swift 6 strict-concurrency build):
   ```bash
   ./scripts/check_all.sh
   ```
3. Keep all pure geometry, scoring, and CoreImage LUT math inside `Packages/VivekcamCore` with unit tests in `Packages/VivekcamCore/Tests/VivekcamCoreTests`.

## Adding `.cube` 3D LUT Presets
- Place 17×17×17 `.cube` files in `Packages/VivekcamCore/Sources/VivekcamCore/Resources/LUTs/`.
- Register the case in `FilmPreset.swift` and add its fallback look in `FilmLookPipeline.swift`.
- Verify `testAllTwelvePresetsLoadAndRenderDistinctOutput` (update count if adding more).
