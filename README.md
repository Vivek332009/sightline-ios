<h1 align="center">Sightline</h1>

<p align="center">
  <strong>On-device AI camera &amp; film studio for iPhone — built with Swift 6, Metal, AVFoundation &amp; Apple Vision.</strong>
</p>

<p align="center">
  <a href="https://github.com/Vivek332009/sightline-ios/actions/workflows/ci.yml"><img src="https://github.com/Vivek332009/sightline-ios/actions/workflows/ci.yml/badge.svg" alt="Sightline CI"></a>
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat&logo=swift&logoColor=white" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/iOS-18%2B-000000?style=flat&logo=apple&logoColor=white" alt="iOS 18+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg?style=flat" alt="MIT License"></a>
</p>

<p align="center">
  <a href="#screenshots">Screenshots</a> •
  <a href="#notable-features">Features</a> •
  <a href="#installation">Installation</a> •
  <a href="#testing--verification">Testing</a> •
  <a href="CONTRIBUTING.md">Contributing</a>
</p>

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/sightline-demo.gif" width="240" alt="Sightline Live Demo" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/camera-hud.jpg" width="220" alt="Sightline Camera Viewfinder and Pro HUD" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/darkroom-gallery.jpg" width="220" alt="Sightline Gallery and Darkroom" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/settings.jpg" width="220" alt="Sightline Settings" />
</p>

---

## Notable Features

- ✨ **On-Device Vision AI Framing:** Scans faces, people, animals, horizon tilt, and saliency locally with adaptive Rule-of-Thirds suggestions and directional coaching.
- 🟨 **Lock-on-Release Yellow Box:** Drag anywhere on the viewfinder to frame a shot; release to lock and smoothly zoom the live Metal preview onto that crop.
- 🎡 **Curved Logarithmic Zoom Dial (`0.5×–8.0×`):** Clean `.5x / 1x / 2x` pills at rest with an interactive Apple Camera-style arc wheel on slide.
- 🎞️ **12 Display P3 Film Looks:** `Clean` + 11 custom 17×17×17 `.cube` 3D LUTs (*Portra 400, Kodachrome 64, CineStill 800T, Tokyo Night, Velvia 50, Matte Fade, Noir HP5, Warm Gold, Cine Cool, Soft Pastel, B&W Classic*) plus **Grain** and **Halation**.
- 🎛️ **Pro Camera HUD & Darkroom:** Live luma histogram, manual ISO & shutter stops, AE/AF lock, Glow fill light, `3:4 / 4:5 / 1:1 / 9:16` aspect ratios, Bayer/ProRAW, and non-destructive before/after Darkroom editing.
- 🔒 **100% Private & Offline:** Zero accounts, zero tracking, zero subscriptions.

---

## Installation

### Build & Run from Source (Mac + Xcode 16+)

1. Install **Xcode 16+** from the Mac App Store and [XcodeGen](https://github.com/yonaskolb/XcodeGen):
   ```bash
   brew install xcodegen
   ```
2. Clone the repository and generate `Sightline.xcodeproj`:
   ```bash
   git clone https://github.com/Vivek332009/sightline-ios.git
   cd sightline-ios
   ./setup_xcode.sh
   open Sightline.xcodeproj
   ```
3. In Xcode:
   - Select the **Sightline** target → **Signing & Capabilities** → choose your free Apple ID **Personal Team**.
   - Connect your **iPhone** via USB (or Wi-Fi debugging) and press **Cmd + R**.
   - On your iPhone: **Settings → General → VPN & Device Management** → **Trust** your Apple ID.

### Install `.ipa` on iPhone (SideStore / AltStore)

1. Download **[Sightline-v1.0.0-unsigned.ipa](https://github.com/Vivek332009/sightline-ios/releases/download/v1.0.0/Sightline-v1.0.0-unsigned.ipa)** on your iPhone (or browse [GitHub Releases](https://github.com/Vivek332009/sightline-ios/releases)).
2. Open **SideStore** or **AltStore** on your iPhone → **My Apps** → **`+`** → select the downloaded `.ipa` file.
3. SideStore/AltStore will sign it with your Apple ID and install **Sightline** onto your Home Screen.

---

## Testing & Verification

All geometry, zoom math, Vision composition scoring, pending clip recovery, and Core Image `.cube` LUT logic live in `Packages/VivekcamCore`:

```bash
./scripts/check_all.sh
```

Or run only the SwiftPM core suite:

```bash
swift test --package-path Packages/VivekcamCore
```

---

## License

Released under the [MIT License](LICENSE). Contributions welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).
