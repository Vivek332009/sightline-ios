# Sightline

Free, open-source native iOS 18+ camera & framing app for iPhone (built for **iPhone 17** and compatible with any iOS 18+ iPhone; project/package folder remains `Vivekcam`).

## Features
- **True `0.5x`–`8x` Multi-Lens Camera:** Discovers triple/dual-wide virtual cameras (`AVFoundation`) and maps `.5x` ultra-wide through `8x` safely based on device capabilities.
- **Lock-on-Release Yellow Framing Box:** Drag anywhere on the `3:4` viewfinder to frame an off-center or centered shot; lifting your finger triggers a haptic tick and smoothly zooms the live Metal preview onto that exact crop.
- **Offline `✨` AI Scene Scan:** Uses Apple's built-in **Vision** detectors (faces, humans, animals, horizon, attention saliency, and objectness saliency) with rule-of-thirds scoring to find up to 3 curated crops inside wide scenes, auto-invalidating when you rotate `> 6°`.
- **12 Live Metal Film Looks (`Clean` + 11 Studio 3D `.cube` LUTs):** `Clean`, `Warm Gold`, `Cine Cool`, `Soft Pastel`, `B&W Classic`, `Portra 400`, `Kodachrome 64`, `CineStill 800T`, `Tokyo Night`, `Velvia 50`, `Matte Fade`, and `Noir HP5` plus **Grain** and **Halation** toggles.
- **Camera Roll Photo Import & Darkroom:** Re-frame, compare before/after, and scan existing photos from your Photos library without overwriting originals.

---

## Setup & Run on iPhone 17 (Free Signing / SideStore)

1. **Install Xcode** from the Mac App Store (required once to build iOS apps).
2. **Generate `Vivekcam.xcodeproj`:**
   ```bash
   ./setup_xcode.sh
   ```
3. **Sign & Run:**
   - Open `Vivekcam.xcodeproj` in Xcode.
   - Select the `Vivekcam` target → **Signing & Capabilities** → pick your free Apple ID **Personal Team**.
   - Connect your **iPhone 17** via USB (or enable Wi-Fi debugging), trust your developer certificate in **Settings → General → VPN & Device Management**, and press **Cmd+R**.
   - *(Tip: Free personal-team signatures expire every 7 days unless refreshed from Xcode over Wi-Fi (`Window → Devices and Simulators → Connect via network`) or automatically over Wi-Fi using **SideStore**.)*
4. **Quick Launch via iPhone 17 Action Button:**
   - Open **Settings → Action Button → Shortcut → Open App → Sightline** so one press launches Sightline like the stock Camera.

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
