# Sightline

Free, open-source native iOS 18+ camera & framing app for iPhone (built for **iPhone 17** and compatible with any iOS 18+ iPhone).

## Features
- **True `0.5x`–`8x` Multi-Lens Camera:** Discovers triple/dual-wide virtual cameras (`AVFoundation`) and maps `.5x` ultra-wide through `8x` safely based on device capabilities.
- **Lock-on-Release Yellow Framing Box:** Drag anywhere on the `3:4` viewfinder to frame an off-center or centered shot; lifting your finger triggers a haptic tick and smoothly zooms the live Metal preview onto that exact crop.
- **Offline `✨` AI Scene Scan:** Uses Apple's built-in **Vision** detectors (faces, humans, animals, horizon, attention saliency, and objectness saliency) with rule-of-thirds scoring to find up to 3 curated crops inside wide scenes, auto-invalidating when you rotate `> 6°`.
- **12 Live Metal Film Looks (`Clean` + 11 Studio 3D `.cube` LUTs):** `Clean`, `Warm Gold`, `Cine Cool`, `Soft Pastel`, `B&W Classic`, `Portra 400`, `Kodachrome 64`, `CineStill 800T`, `Tokyo Night`, `Velvia 50`, `Matte Fade`, and `Noir HP5` plus **Grain** and **Halation** toggles.
- **Camera Roll Photo Import & Darkroom:** Re-frame, compare before/after, and scan existing photos from your Photos library without overwriting originals.

---

## How to Download & Install (Free, iOS 18+)

### Option 1: Directly on iPhone (Using SideStore or AltStore)
> **Note:** SideStore and AltStore are **not** on the Apple App Store. Install SideStore/AltStore **once** from their official website using a Mac or Windows PC; after that, you can install and refresh Sightline directly on your iPhone without a computer.

1. **One-time setup:** Follow the guide at **[sidestore.io](https://sidestore.io/)** (recommended) or **[altstore.io](https://altstore.io/)** to install SideStore/AltStore on your iPhone.
2. **One-tap download:** Tap **[Download Sightline.ipa](https://github.com/Vivek332009/sightline-ios/releases/latest/download/Sightline.ipa)** on your iPhone in Safari.
3. **Install:** Open the **Files** app → tap `Sightline.ipa` → Share → open in **SideStore** (or **AltStore**).
4. **Trust & Open:** Go to **Settings → General → VPN & Device Management**, trust your Apple ID, and launch **Sightline**.

### Option 2: From Mac using Xcode (For Developers)

1. **Install Xcode 16+** from the Mac App Store and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
2. **Clone & Generate `Sightline.xcodeproj`:**
   ```bash
   git clone https://github.com/Vivek332009/sightline-ios.git
   cd sightline-ios
   ./setup_xcode.sh
   open Sightline.xcodeproj
   ```
3. **Sign & Run:**
   - Select the **Sightline** target → **Signing & Capabilities** → pick your free Apple ID **Personal Team**.
   - Connect your **iPhone** via USB (or Wi-Fi debugging), trust your developer certificate in **Settings → General → VPN & Device Management**, and press **Cmd + R**.
4. **Quick Launch via iPhone Action Button:**
   - Open **Settings → Action Button → Shortcut → Open App → Sightline**.

---

## Running Core Unit Tests & Full Verification (Swift 6)
All geometry, zoom math, Vision composition scoring, and CoreImage `.cube` LUT pipeline logic live in `Packages/VivekcamCore` and run directly with SwiftPM:

```bash
./scripts/check_all.sh
```

Or run only the SwiftPM core suite:

```bash
swift test --package-path Packages/VivekcamCore
```

## License
Released under the [MIT License](LICENSE). Contributions welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).
