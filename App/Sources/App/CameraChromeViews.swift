import AVFoundation
import SwiftUI
import UIKit
import VivekcamCore

struct FilmButtonAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

struct GalleryThumbAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

struct ViewfinderAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

struct CameraTopBar: View {
    let aspectLabel: String
    let supportsRAW: Bool
    let effectiveRAWActive: Bool
    @Binding var preferRAWCapture: Bool
    let palette: EditorialPalette
    let isGlowActive: Bool
    let autoShootEnabled: Bool
    @Binding var showAspectPopover: Bool
    @Binding var showOptionsPopover: Bool
    let hasReferenceImage: Bool
    let onFlipCamera: () -> Void

    private var barInk: Color {
        isGlowActive ? Color(white: 0.12) : palette.primaryText
    }

    private var barSurface: Color {
        isGlowActive ? Color.black.opacity(0.08) : palette.cardSurface
    }

    private var barAccent: Color {
        isGlowActive ? EditorialPalette.maroon : palette.accent
    }

    private var barOnAccent: Color {
        isGlowActive ? .white : palette.onAccentText
    }

    var body: some View {
        ZStack {
            Text("sightline")
                .font(.system(size: 20, weight: .bold, design: .serif))
                .italic()
                .foregroundStyle(barInk)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                            showAspectPopover.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "rectangle.portrait")
                                .font(.system(size: 11, weight: .regular))
                            Text(aspectLabel)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                            Image(systemName: showAspectPopover ? "chevron.up" : "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(barInk.opacity(0.65))
                        }
                        .foregroundStyle(showAspectPopover ? barOnAccent : barInk)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(showAspectPopover ? barAccent : barSurface, in: Capsule())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Aspect Ratio")
                    .accessibilityValue(aspectLabel)
                    .accessibilityIdentifier("aspect_ratio_button")

                    if supportsRAW {
                        let showingRAW = preferRAWCapture && effectiveRAWActive
                        Button {
                            preferRAWCapture.toggle()
                        } label: {
                            Text(showingRAW ? "RAW" : "HEIF")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(showingRAW ? barOnAccent : barInk.opacity(0.85))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(showingRAW ? barAccent : barSurface)
                                )
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Capture Format")
                        .accessibilityValue(showingRAW ? "RAW" : (preferRAWCapture ? "HEIF fallback" : "HEIF"))
                        .accessibilityIdentifier("capture_format_button")
                    }

                    if autoShootEnabled {
                        Text("AUTO")
                            .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                            .tracking(0.6)
                            .foregroundStyle(barOnAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(barAccent, in: Capsule())
                            .accessibilityLabel("Auto-Shoot enabled")
                            .accessibilityIdentifier("auto_shoot_badge")
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    Button(action: onFlipCamera) {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(barInk)
                            .frame(width: 40, height: 40)
                            .background(barSurface, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Flip Camera")
                    .accessibilityIdentifier("flip_camera_button")

                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            showOptionsPopover.toggle()
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(showOptionsPopover ? barOnAccent : barInk)
                            .frame(width: 40, height: 40)
                            .background(showOptionsPopover ? barAccent : barSurface, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Camera Options")
                    .accessibilityIdentifier("camera_options_menu")
                }
            }
        }
        .frame(minHeight: 44)
    }
}

struct AspectRatioPopoverOverlay: View {
    let selectedAspect: AspectPreset
    let onSelect: (AspectPreset) -> Void
    let onDismiss: () -> Void

    private let frameYellow = EditorialPalette.frameYellow
    @State private var tapTick = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: onDismiss) {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss Aspect Ratio")

            VStack(alignment: .leading, spacing: 6) {
                Text("ASPECT RATIO")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 10)
                    .padding(.top, 4)
                    .padding(.bottom, 2)

                ForEach(AspectPreset.allCases, id: \.self) { preset in
                    let isSelected = preset == selectedAspect
                    Button {
                        tapTick += 1
                        onSelect(preset)
                        onDismiss()
                    } label: {
                        HStack(spacing: 10) {
                            aspectIcon(for: preset, isSelected: isSelected)
                            Text(preset.label)
                                .font(.system(size: 14, weight: isSelected ? .bold : .medium, design: .monospaced))
                                .foregroundStyle(.white)
                            Text(subtitle(for: preset))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.45))
                            Spacer(minLength: 8)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(frameYellow)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .frame(minHeight: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? Color.white.opacity(0.11) : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Aspect \(preset.label)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(8)
            .frame(width: 214)
            .background(Color(white: 0.11).opacity(0.96), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 20, y: 10)
            .padding(.top, 56)
            .padding(.leading, 18)
            .sensoryFeedback(.selection, trigger: tapTick)
        }
    }

    private func subtitle(for preset: AspectPreset) -> String {
        switch preset {
        case .threeFour: return "Default"
        case .fourFive: return "Portrait"
        case .oneOne: return "Square"
        case .nineSixteen: return "Reels"
        }
    }

    private func aspectIcon(for preset: AspectPreset, isSelected: Bool) -> some View {
        let size: CGSize = {
            switch preset {
            case .threeFour: return CGSize(width: 12, height: 16)
            case .fourFive: return CGSize(width: 13, height: 16)
            case .oneOne: return CGSize(width: 14, height: 14)
            case .nineSixteen: return CGSize(width: 9, height: 16)
            }
        }()
        return RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .stroke(isSelected ? frameYellow : Color.white.opacity(0.72), lineWidth: 1.4)
            .frame(width: size.width, height: size.height)
            .frame(width: 18, height: 18)
    }
}

enum RevealCaptionStyle: String, CaseIterable, Sendable {
    case bold
    case editorial
    case mono

    var title: String {
        switch self {
        case .bold: return "Bold"
        case .editorial: return "Editorial"
        case .mono: return "Mono"
        }
    }
}

struct SightlineSettingsSheet: View {
    @Binding var themeMode: StudioThemeMode
    @Binding var showProHUD: Bool
    @Binding var showGrid: Bool
    @Binding var autoShootEnabled: Bool
    @Binding var mirrorFrontCamera: Bool
    let supportsRAW: Bool
    @Binding var preferRAWCapture: Bool
    let hasReferenceImage: Bool
    let onClearReference: () -> Void
    let onPickReference: () -> Void
    let onDismiss: () -> Void

    @AppStorage("sightline.revealCaptionStyle") private var captionStyleRaw: String = RevealCaptionStyle.bold.rawValue
    private let frameYellow = EditorialPalette.frameYellow
    @State private var tapTick = 0

    private var cardBG: Color { Color(white: 0.11) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    sectionHeader("CAMERA")
                    VStack(spacing: 0) {
                        toggleRow(title: "Gridlines", isOn: $showGrid)
                        rowDivider
                        toggleRow(title: "Pro HUD & Histogram", isOn: $showProHUD)
                        rowDivider
                        toggleRow(title: "Auto-Shoot on Lock", isOn: $autoShootEnabled)
                        rowDivider
                        toggleRow(title: "Mirror Front Camera", isOn: $mirrorFrontCamera)
                        rowDivider
                        referenceRow
                    }
                    .background(cardBG, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    sectionHeader("REVEAL STORY CAPTION")
                    HStack(spacing: 10) {
                        ForEach(RevealCaptionStyle.allCases, id: \.self) { style in
                            captionCard(style)
                        }
                    }
                    .padding(12)
                    .background(cardBG, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    sectionHeader("CAPTURE & STUDIO")
                    VStack(spacing: 0) {
                        if supportsRAW {
                            toggleRow(title: "Keep RAW Originals", isOn: $preferRAWCapture)
                            rowDivider
                        }
                        HStack {
                            Text("Appearance")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.white)
                            Spacer()
                            HStack(spacing: 4) {
                                themeChip(title: "Obsidian", mode: .obsidian)
                                themeChip(title: "Cream", mode: .cream)
                            }
                            .padding(3)
                            .background(Color.white.opacity(0.08), in: Capsule())
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    .background(cardBG, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    sectionHeader("SIGHTLINE")
                    VStack(spacing: 0) {
                        infoRow(title: "Privacy", value: "100% On-Device")
                        rowDivider
                        infoRow(title: "License", value: "MIT Open Source")
                        rowDivider
                        infoRow(title: "Version", value: "1.0")
                    }
                    .background(cardBG, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 32, height: 32)
                            .background(Color.white.opacity(0.14), in: Circle())
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Circle())
                    }
                    .accessibilityLabel("Dismiss Studio Options")
                }
            }
            .sensoryFeedback(.selection, trigger: tapTick)
        }
        .preferredColorScheme(.dark)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            .tracking(0.8)
            .foregroundStyle(.white.opacity(0.48))
            .padding(.horizontal, 4)
            .padding(.bottom, -12)
    }

    private var rowDivider: some View {
        Divider()
            .background(Color.white.opacity(0.08))
            .padding(.leading, 16)
    }

    private func toggleRow(title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
        }
        .tint(frameYellow)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var referenceRow: some View {
        HStack {
            Text("Reference Overlay")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
            Spacer()
            if hasReferenceImage {
                Button("Clear") {
                    tapTick += 1
                    onClearReference()
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(frameYellow)
                .padding(.trailing, 8)
            }
            Button(hasReferenceImage ? "Change" : "Choose") {
                tapTick += 1
                onDismiss()
                onPickReference()
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(frameYellow)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func infoRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
            Spacer()
            Text(value)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.white.opacity(0.48))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func captionCard(_ style: RevealCaptionStyle) -> some View {
        let active = captionStyleRaw == style.rawValue
        let previewFont: Font = {
            switch style {
            case .bold: return .system(size: 14, weight: .bold)
            case .editorial: return .system(size: 14, weight: .semibold, design: .serif).italic()
            case .mono: return .system(size: 13, weight: .bold, design: .monospaced)
            }
        }()

        return Button {
            tapTick += 1
            captionStyleRaw = style.rawValue
        } label: {
            VStack(spacing: 6) {
                Text("What I see")
                    .font(previewFont)
                    .foregroundStyle(active ? frameYellow : .white.opacity(0.88))
                    .lineLimit(1)
                Text(style.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(active ? frameYellow : Color.white.opacity(0.08), lineWidth: active ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func themeChip(title: String, mode: StudioThemeMode) -> some View {
        let active = themeMode == mode
        return Button {
            tapTick += 1
            themeMode = mode
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? .black : .white.opacity(0.75))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? frameYellow : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct CameraToolDock: View {
    let palette: EditorialPalette
    let themeMode: StudioThemeMode
    let selectedPresetName: String
    @Binding var timerSeconds: Int
    @Binding var sessionTargetCount: Int
    @Binding var isGlowActive: Bool
    @Binding var showFilmPopover: Bool
    let flashMode: AVCaptureDevice.FlashMode
    let isContinuousTorchOn: Bool
    let onResetWide: () -> Void
    let onCycleFlash: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectionTick = 0

    private var flashSymbolName: String {
        if isContinuousTorchOn {
            return "flashlight.on.fill"
        }
        switch flashMode {
        case .off: return "bolt.slash"
        case .auto: return "bolt.badge.automatic"
        case .on: return "bolt.fill"
        @unknown default: return "bolt.slash"
        }
    }

    private var flashAccessibilityValue: String {
        if isContinuousTorchOn {
            return "Torch Always On"
        }
        switch flashMode {
        case .off: return "Off"
        case .auto: return "Auto"
        case .on: return "Flash On Click"
        @unknown default: return "Off"
        }
    }

    private var timerAccessibilityValue: String {
        timerSeconds > 0 ? "\(timerSeconds) seconds" : "Off"
    }

    private var burstAccessibilityValue: String {
        sessionTargetCount > 1 ? "\(sessionTargetCount) shots" : "Single shot"
    }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                selectionTick += 1
                onResetWide()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset Framing")
            .accessibilityIdentifier("reset_wide_button")

            Button {
                selectionTick += 1
                switch timerSeconds {
                case 0: timerSeconds = 3
                case 3: timerSeconds = 5
                case 5: timerSeconds = 10
                default: timerSeconds = 0
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "timer")
                    if timerSeconds > 0 {
                        Text("\(timerSeconds)s")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                    }
                }
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(timerSeconds > 0 ? palette.accent : palette.primaryText)
                .frame(minWidth: 42, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Timer")
            .accessibilityValue(timerAccessibilityValue)
            .accessibilityIdentifier("timer_session_button")

            Button {
                selectionTick += 1
                switch sessionTargetCount {
                case 1: sessionTargetCount = 3
                case 3: sessionTargetCount = 5
                default: sessionTargetCount = 1
                }
            } label: {
                HStack(spacing: 2.5) {
                    Image(systemName: "square.stack")
                    if sessionTargetCount > 1 {
                        Text("\(sessionTargetCount)×")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                    }
                }
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(sessionTargetCount > 1 ? palette.accent : palette.primaryText)
                .frame(minWidth: 42, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Photo Count")
            .accessibilityValue(burstAccessibilityValue)
            .accessibilityIdentifier("burst_count_button")

            Button {
                selectionTick += 1
                if reduceMotion {
                    isGlowActive.toggle()
                } else {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isGlowActive.toggle()
                    }
                }
            } label: {
                Image(systemName: isGlowActive ? "lightbulb.fill" : "lightbulb")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isGlowActive ? palette.accent : palette.primaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Glow Fill Light")
            .accessibilityValue(isGlowActive ? "On" : "Off")
            .accessibilityIdentifier("glow_fill_button")

            Button {
                selectionTick += 1
                onCycleFlash()
            } label: {
                Image(systemName: flashSymbolName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle((flashMode == .off && !isContinuousTorchOn) ? palette.primaryText : palette.accent)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Flash Mode")
            .accessibilityValue(flashAccessibilityValue)
            .accessibilityIdentifier("flash_mode_button")

            Button {
                selectionTick += 1
                if reduceMotion {
                    showFilmPopover.toggle()
                } else {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showFilmPopover.toggle()
                    }
                }
            } label: {
                Image(systemName: "camera.aperture")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(palette.onAccentText)
                    .frame(width: 36, height: 36)
                    .background(palette.accent, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Film Looks")
            .accessibilityValue(selectedPresetName)
            .accessibilityIdentifier("film_looks_button")
            .anchorPreference(key: FilmButtonAnchorKey.self, value: .bounds) { $0 }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .background(palette.cardSurface, in: Capsule())
        .shadow(color: .black.opacity(themeMode == .cream ? 0.08 : 0.0), radius: 10, y: 3)
        .sensoryFeedback(.selection, trigger: selectionTick)
    }
}

struct GlowSwatch: Identifiable, Sendable {
    let id: Int
    let name: String
    let color: Color
}

struct GlowControlsBar: View {
    @Binding var isGlowActive: Bool
    @Binding var glowBrightness: Double
    @Binding var glowColorIndex: Int
    let swatches: [GlowSwatch]
    let maroon: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Text("GLOW")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(white: 0.15))
                Slider(value: $glowBrightness, in: 0.35...1.0)
                    .tint(maroon)
                    .accessibilityLabel("Glow brightness")
                    .accessibilityValue("\(Int((glowBrightness * 100).rounded())) percent")
                Text("\(Int((glowBrightness * 100).rounded()))%")
                    .font(.system(size: 11, weight: .bold, design: .serif))
                    .italic()
                    .monospacedDigit()
                    .foregroundStyle(Color(white: 0.2))
                    .frame(width: 34, alignment: .trailing)
                    .accessibilityHidden(true)
                Button {
                    if reduceMotion {
                        isGlowActive = false
                    } else {
                        withAnimation(.easeOut(duration: 0.18)) { isGlowActive = false }
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(white: 0.2))
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.85), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Glow")
                .accessibilityIdentifier("glow_fill_close")
            }

            HStack(spacing: 0) {
                ForEach(swatches) { swatch in
                    let isSelected = swatch.id == glowColorIndex
                    Button {
                        glowColorIndex = swatch.id
                    } label: {
                        Circle()
                            .fill(swatch.color)
                            .frame(width: 24, height: 24)
                            .overlay(
                                Circle()
                                    .stroke(isSelected ? maroon : Color.black.opacity(0.18), lineWidth: isSelected ? 2.5 : 1)
                            )
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Glow color \(swatch.name)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .sensoryFeedback(.selection, trigger: glowColorIndex)
    }
}

struct ZoomPillBar: View {
    let capabilities: ZoomDeviceCapabilities
    let activeZoom: ZoomPreset
    let activeDisplayZoom: CGFloat
    let zoomedTarget: CGFloat?
    let rotationDegrees: Double
    let palette: EditorialPalette
    let onSelectPreset: (ZoomPreset) -> Void
    let onScrubZoom: (CGFloat) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectionTick = 0
    @State private var isDialExpanded = false
    @State private var dragStartZoom: CGFloat?
    @State private var collapseTask: Task<Void, Never>?

    private var minZoom: CGFloat {
        max(capabilities.hasUltraWide ? 0.5 : 1.0, ZoomMath.displayZoom(for: capabilities.minFactor, capabilities: capabilities))
    }

    private var maxZoom: CGFloat {
        max(minZoom, min(8.0, ZoomMath.displayZoom(for: capabilities.maxFactor, capabilities: capabilities)))
    }

    var body: some View {
        let allPresets = ZoomMath.availablePresets(for: capabilities)
        let pillPresets = allPresets.filter { $0.rawValue <= 2.01 }
        let currentZoom = zoomedTarget ?? activeDisplayZoom
        let isCustomZoom = zoomedTarget != nil || !pillPresets.contains(where: { abs($0.rawValue - currentZoom) < 0.06 })
        let liveSlotPreset: ZoomPreset? = {
            guard isCustomZoom else { return nil }
            return pillPresets.last(where: { $0.rawValue <= currentZoom + 0.05 }) ?? pillPresets.first
        }()

        ZStack(alignment: .bottom) {
            if isDialExpanded {
                arcZoomDialOverlay(currentZoom: currentZoom, presets: allPresets)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.88, anchor: .bottom).combined(with: .opacity))
            } else {
                HStack(spacing: 0) {
                    ForEach(pillPresets) { preset in
                        let isLiveSlot = (preset == liveSlotPreset) && isCustomZoom
                        let isSelected = isLiveSlot || (!isCustomZoom && activeZoom == preset)
                        let labelText: String = {
                            if isLiveSlot {
                                return String(format: "%.1fx", currentZoom)
                            }
                            return preset.label
                        }()

                        Button {
                            selectionTick += 1
                            collapseTask?.cancel()
                            onSelectPreset(preset)
                        } label: {
                            Text(labelText)
                                .font(.system(size: 11, weight: isSelected ? .bold : .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? palette.onAccentText : .white.opacity(0.92))
                                .rotationEffect(.degrees(rotationDegrees))
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: rotationDegrees)
                                .frame(width: isLiveSlot ? 42 : 34, height: 34)
                                .background(
                                    Circle()
                                        .fill(isSelected ? palette.accent : Color.white.opacity(0.14))
                                )
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Zoom \(labelText)")
                        .accessibilityValue(isSelected ? "Active" : "")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 6)
                .background(Color.black.opacity(0.45), in: Capsule())
                .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    collapseTask?.cancel()
                    if dragStartZoom == nil {
                        dragStartZoom = currentZoom
                        selectionTick += 1
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                            isDialExpanded = true
                        }
                    }
                    let start = dragStartZoom ?? currentZoom
                    let updated = Self.logarithmicScrubZoom(
                        startZoom: start,
                        translationX: value.translation.width,
                        minZoom: minZoom,
                        maxZoom: maxZoom
                    )
                    if Int((updated * 5).rounded()) != Int((currentZoom * 5).rounded()) {
                        selectionTick += 1
                    }
                    onScrubZoom(updated)
                }
                .onEnded { _ in
                    dragStartZoom = nil
                    scheduleDialCollapse()
                }
        )
        .sensoryFeedback(.selection, trigger: selectionTick)
    }

    @ViewBuilder
    private func arcZoomDialOverlay(currentZoom: CGFloat, presets: [ZoomPreset]) -> some View {
        let logMin = log2(Double(minZoom))
        let logMax = max(logMin + 0.01, log2(Double(maxZoom)))
        let currentNorm = (log2(Double(min(max(currentZoom, minZoom), maxZoom))) - logMin) / (logMax - logMin)
        let totalSpanDeg = 112.0

        ZStack(alignment: .top) {
            Canvas { context, size in
                let radius: CGFloat = 228
                let center = CGPoint(x: size.width * 0.5, y: radius + 12)
                let arcThickness: CGFloat = 84

                // Semi-circular dark translucent dial backdrop
                var arcPath = Path()
                arcPath.addArc(
                    center: center,
                    radius: radius - arcThickness * 0.42,
                    startAngle: .degrees(-136),
                    endAngle: .degrees(-44),
                    clockwise: false
                )
                context.stroke(
                    arcPath,
                    with: .color(Color.black.opacity(0.62)),
                    style: StrokeStyle(lineWidth: arcThickness, lineCap: .butt)
                )

                // Radial tick marks along the curved arc
                let totalTicks = 48
                for idx in 0...totalTicks {
                    let t = Double(idx) / Double(totalTicks)
                    let thetaDeg = (t - currentNorm) * totalSpanDeg
                    guard abs(thetaDeg) <= 44 else { continue }
                    let theta = thetaDeg * .pi / 180.0
                    let isMajor = idx % 12 == 0
                    let isMid = idx % 6 == 0 && !isMajor
                    let outerR = radius - 3
                    let innerR = outerR - (isMajor ? 15 : (isMid ? 10 : 6))
                    let p1 = CGPoint(x: center.x + outerR * sin(theta), y: center.y - outerR * cos(theta))
                    let p2 = CGPoint(x: center.x + innerR * sin(theta), y: center.y - innerR * cos(theta))
                    var tick = Path()
                    tick.move(to: p1)
                    tick.addLine(to: p2)
                    let edgeFade = max(0.0, 1.0 - pow(abs(thetaDeg) / 44.0, 2.2))
                    context.stroke(
                        tick,
                        with: .color(Color.white.opacity((isMajor ? 0.95 : (isMid ? 0.65 : 0.36)) * edgeFade)),
                        lineWidth: isMajor ? 1.8 : 1.0
                    )
                }

                // Major lens stop numbers + focal lengths along the arc
                for preset in presets {
                    let pNorm = (log2(Double(preset.rawValue)) - logMin) / (logMax - logMin)
                    let thetaDeg = (pNorm - currentNorm) * totalSpanDeg
                    guard abs(thetaDeg) <= 40 else { continue }
                    let theta = thetaDeg * .pi / 180.0
                    let edgeFade = max(0.0, 1.0 - pow(abs(thetaDeg) / 40.0, 2.2))
                    let isNearCurrent = abs(Double(currentZoom) - Double(preset.rawValue)) < 0.08
                    guard !isNearCurrent else { continue }

                    let labelR = radius - 34
                    let lx = center.x + labelR * sin(theta)
                    let ly = center.y - labelR * cos(theta)
                    let stopText = Text(preset.label.replacingOccurrences(of: "x", with: ""))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white.opacity(0.9 * edgeFade))
                    context.drawLayer { ctx in
                        ctx.translateBy(x: lx, y: ly)
                        ctx.rotate(by: .radians(theta))
                        ctx.draw(stopText, at: .zero)
                    }

                    let mm = Int((Double(preset.rawValue) * 26.0).rounded())
                    let mmR = radius - 52
                    let mx = center.x + mmR * sin(theta)
                    let my = center.y - mmR * cos(theta)
                    let mmText = Text("\(mm)MM")
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.45 * edgeFade))
                    context.drawLayer { ctx in
                        ctx.translateBy(x: mx, y: my)
                        ctx.rotate(by: .radians(theta))
                        ctx.draw(mmText, at: .zero)
                    }
                }
            }
            .frame(width: 336, height: 106)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.12),
                        .init(color: .black, location: 0.88),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )

            // Fixed top-center yellow indicator needle + live zoom readout
            VStack(spacing: 4) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 0))
                    path.addLine(to: CGPoint(x: 8, y: 0))
                    path.addLine(to: CGPoint(x: 4, y: 8))
                    path.closeSubpath()
                }
                .fill(palette.accent)
                .frame(width: 8, height: 8)
                .padding(.top, 10)

                Text(String(format: "%.1fx", currentZoom))
                    .font(.system(size: 14, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)
                    .padding(.top, 12)
            }
        }
        .frame(width: 336, height: 106)
    }

    private func scheduleDialCollapse() {
        collapseTask?.cancel()
        collapseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85)) {
                isDialExpanded = false
            }
        }
    }

    private static func logarithmicScrubZoom(
        startZoom: CGFloat,
        translationX: CGFloat,
        minZoom: CGFloat,
        maxZoom: CGFloat
    ) -> CGFloat {
        let logMin = log2(Double(minZoom))
        let logMax = max(logMin + 0.01, log2(Double(maxZoom)))
        let startLog = log2(Double(min(max(startZoom, minZoom), maxZoom)))
        // Dragging right zooms out; dragging left zooms in (natural iOS Camera wheel feel)
        let deltaLog = Double(-translationX / 150.0) * (logMax - logMin) * 0.5
        let clampedLog = min(max(startLog + deltaLog, logMin), logMax)
        return CGFloat(pow(2.0, clampedLog))
    }
}

struct CameraShutterBar: View {
    let cornerThumb: UIImage?
    let cornerIsVideo: Bool
    let themeMode: StudioThemeMode
    let palette: EditorialPalette
    let sessionShotCountBadge: Int
    let sessionShotIndex: Int
    let sessionTargetCount: Int
    let isRecordingVideo: Bool
    let isReady: Bool
    let isCapturing: Bool
    let isScanning: Bool
    let countdownRemaining: Int?
    let timerSeconds: Int
    let phase: FramingPhase
    let onOpenGallery: () -> Void
    let onStartHoldRecording: () async -> Void
    let onFinishHoldRecording: () async -> Void
    let onShutterTap: () async -> Void
    let onCancelCountdown: () -> Void
    let onScanTap: () async -> Void
    let onResetWide: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPressed = false
    @State private var pendingVideoStart = false
    @State private var longPressTask: Task<Void, Never>?
    @State private var isArmingVideo = false
    @State private var armingProgress: CGFloat = 0
    @State private var pulseActive = false

    private let recRed = Color(red: 0.94, green: 0.22, blue: 0.24)

    var body: some View {
        HStack {
            ZStack(alignment: .topTrailing) {
                let cornerBorder = themeMode == .cream ? Color.black.opacity(0.18) : Color.white.opacity(0.28)
                CornerThumbnailView(
                    image: cornerThumb,
                    isVideo: cornerIsVideo,
                    borderColor: cornerBorder,
                    onTap: onOpenGallery
                )
                .anchorPreference(key: GalleryThumbAnchorKey.self, value: .bounds) { $0 }

                if sessionShotCountBadge > 1 {
                    Text("\(sessionShotCountBadge)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.onAccentText)
                        .frame(width: 18, height: 18)
                        .background(palette.accent, in: Circle())
                        .offset(x: 6, y: -6)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }

            Spacer()

            shutterControl

            Spacer()

            rightActionControl
        }
        .onDisappear {
            cancelPendingHold()
        }
        .onChange(of: isReady) { _, ready in
            if !ready {
                let wasRecording = isRecordingVideo
                cancelPendingHold()
                if wasRecording {
                    Task { await onFinishHoldRecording() }
                }
            }
        }
    }

    private var shutterControl: some View {
        let isCancelState = countdownRemaining != nil
        return ZStack {
            let ringColor = isRecordingVideo ? recRed : (isArmingVideo ? recRed.opacity(0.45) : palette.accent.opacity(0.35))
            let fillColor = (isRecordingVideo || isArmingVideo) ? recRed : palette.accent

            if isRecordingVideo && !reduceMotion {
                Circle()
                    .stroke(recRed, lineWidth: 2.5)
                    .frame(width: 74, height: 74)
                    .scaleEffect(pulseActive ? 1.42 : 1.12)
                    .opacity(pulseActive ? 0.0 : 0.65)
                    .onAppear {
                        pulseActive = false
                        withAnimation(.easeOut(duration: 0.95).repeatForever(autoreverses: false)) {
                            pulseActive = true
                        }
                    }
                    .onDisappear {
                        pulseActive = false
                    }
            }

            Circle()
                .stroke(ringColor, lineWidth: isRecordingVideo ? 4.5 : 3.5)
                .frame(width: 74, height: 74)
                .scaleEffect(isRecordingVideo ? 1.14 : (isArmingVideo ? 1.06 : 1.0))
                .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.72), value: isRecordingVideo || isArmingVideo)

            if sessionTargetCount > 1 && sessionShotIndex > 0 && !isRecordingVideo {
                ForEach(0..<sessionTargetCount, id: \.self) { idx in
                    let step = 1.0 / Double(sessionTargetCount)
                    let gap = 0.025
                    let start = Double(idx) * step + gap * 0.5
                    let end = Double(idx + 1) * step - gap * 0.5
                    Circle()
                        .trim(from: start, to: max(start, end))
                        .stroke(
                            idx < sessionShotIndex ? palette.accent : Color.white.opacity(0.28),
                            style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                        )
                        .frame(width: 78, height: 78)
                        .rotationEffect(.degrees(-90))
                }
            }

            if isArmingVideo && !isRecordingVideo {
                Circle()
                    .trim(from: 0, to: armingProgress)
                    .stroke(recRed, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .frame(width: 74, height: 74)
                    .rotationEffect(.degrees(-90))
            }

            if let remaining = countdownRemaining, timerSeconds > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(remaining) / CGFloat(timerSeconds))
                    .stroke(EditorialPalette.frameYellow, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .frame(width: 74, height: 74)
                    .rotationEffect(.degrees(-90))
            }

            if isCancelState {
                RoundedRectangle(cornerRadius: 31, style: .continuous)
                    .fill(palette.cardSurface)
                    .frame(width: 62, height: 62)
                    .overlay {
                        Image(systemName: "xmark")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(palette.primaryText)
                    }
            } else {
                RoundedRectangle(cornerRadius: isRecordingVideo ? 10 : 31, style: .continuous)
                    .fill(fillColor)
                    .frame(width: isRecordingVideo ? 34 : 62, height: isRecordingVideo ? 34 : 62)
                    .scaleEffect(isRecordingVideo ? 1.0 : (isArmingVideo ? 0.90 : (isCapturing ? 0.88 : 1.0)))
                    .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72), value: isRecordingVideo || isArmingVideo || isCapturing)
            }
        }
        .frame(width: 80, height: 80)
        .contentShape(Circle())
        .opacity((!isReady || (isCapturing && !isCancelState)) ? 0.5 : 1.0)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(
            isRecordingVideo ? "Stop Recording" : (isCancelState ? "Cancel Countdown" : "Capture")
        )
        .accessibilityHint(
            isRecordingVideo || isCancelState ? "" : "Tap for photo, hold to record video"
        )
        .accessibilityIdentifier("shutter_button")
        .accessibilityAction {
            if isRecordingVideo {
                Task { await onFinishHoldRecording() }
            } else if isCancelState {
                onCancelCountdown()
            } else if isReady && !isCapturing {
                Task { await onShutterTap() }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if countdownRemaining != nil {
                        return
                    }
                    guard isReady, !isCapturing, !isPressed, !pendingVideoStart else { return }
                    isPressed = true
                    isArmingVideo = true
                    armingProgress = 0
                    if reduceMotion {
                        armingProgress = 1.0
                    } else {
                        withAnimation(.linear(duration: 0.32)) {
                            armingProgress = 1.0
                        }
                    }
                    longPressTask?.cancel()
                    longPressTask = Task {
                        let generator = UIImpactFeedbackGenerator(style: .soft)
                        generator.prepare()
                        generator.impactOccurred(intensity: 0.30)

                        let intensities: [CGFloat] = [0.50, 0.72, 0.96]
                        for level in intensities {
                            do {
                                try await Task.sleep(for: .milliseconds(80))
                            } catch {
                                return
                            }
                            guard !Task.isCancelled, isPressed, !isCapturing, isReady else { return }
                            generator.impactOccurred(intensity: level)
                        }

                        do {
                            try await Task.sleep(for: .milliseconds(80))
                        } catch {
                            return
                        }
                        guard !Task.isCancelled, isPressed, !isCapturing, isReady else { return }

                        pendingVideoStart = true
                        isArmingVideo = false
                        armingProgress = 0
                        await onStartHoldRecording()
                        let stillPressed = isPressed
                        pendingVideoStart = false
                        if !stillPressed {
                            await onFinishHoldRecording()
                        }
                    }
                }
                .onEnded { _ in
                    longPressTask?.cancel()
                    longPressTask = nil
                    let wasPressed = isPressed
                    let wasPendingVideo = pendingVideoStart
                    isPressed = false
                    isArmingVideo = false
                    armingProgress = 0

                    if countdownRemaining != nil {
                        onCancelCountdown()
                    } else if isRecordingVideo {
                        Task { await onFinishHoldRecording() }
                    } else if wasPendingVideo {
                        // Video start is already in flight; post-await check will stop it cleanly.
                        return
                    } else if wasPressed, isReady, !isCapturing {
                        Task { await onShutterTap() }
                    }
                }
        )
    }

    @ViewBuilder
    private var rightActionControl: some View {
        if sessionTargetCount > 1 && !isRecordingVideo {
            let remaining = sessionShotIndex > 0
                ? max(0, sessionTargetCount - sessionShotIndex + 1)
                : sessionTargetCount
            VStack(spacing: 0) {
                Text("\(remaining)")
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                    .italic()
                    .monospacedDigit()
                    .foregroundStyle(palette.primaryText)
                Text("LEFT")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(palette.primaryText.opacity(0.62))
            }
            .frame(width: 44, height: 44)
            .accessibilityLabel("\(remaining) shots left")
        } else {
            switch phase {
        case .idle:
            Button {
                Task { await onScanTap() }
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .frame(width: 44, height: 44)
                    .background(palette.cardSurface, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(isScanning)
            .accessibilityLabel("Scan Scene")
            .accessibilityIdentifier("scan_scene_button")

        case .sizing, .locked:
            Button(action: onResetWide) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.primaryText)
                    .frame(width: 44, height: 44)
                    .background(palette.cardSurface, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel framing")
            .accessibilityIdentifier("cancel_framing_button")

        case .zoomed:
            Button(action: onResetWide) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(palette.onAccentText)
                    .frame(width: 44, height: 44)
                    .background(palette.accent, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset to wide lens")
            .accessibilityIdentifier("reset_zoom_button")
        }
        }
    }

    private func cancelPendingHold() {
        longPressTask?.cancel()
        longPressTask = nil
        isPressed = false
        pendingVideoStart = false
        isArmingVideo = false
        armingProgress = 0
    }
}

struct CameraPermissionOverlay: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "camera.fill")
                .font(.system(size: 28))
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
            Text("Camera access needed")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(EditorialPalette.frameYellow, in: Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.85))
    }
}

struct ShotRecipe: Identifiable, Codable, Equatable {
    let id: UUID
    let name: String
    let presetRaw: String
    let grain: Bool
    let halation: Bool
    let aspectRaw: String

    var preset: FilmPreset { FilmPreset(rawValue: presetRaw) ?? .clean }
    var aspect: AspectPreset { AspectPreset(rawValue: aspectRaw) ?? .threeFour }
}

@Observable
@MainActor
final class ShotRecipeStore {
    static let shared = ShotRecipeStore()
    private static let storageKey = "sightline_saved_shot_recipes_v1"
    private(set) var recipes: [ShotRecipe] = []

    private init() {
        load()
    }

    func saveCurrent(preset: FilmPreset, grain: Bool, halation: Bool, aspect: AspectPreset) {
        var tags = [preset.displayName]
        if grain { tags.append("Grain") }
        if halation { tags.append("Halation") }
        tags.append(aspect.label)
        let recipe = ShotRecipe(
            id: UUID(),
            name: tags.joined(separator: " · "),
            presetRaw: preset.rawValue,
            grain: grain,
            halation: halation,
            aspectRaw: aspect.rawValue
        )
        recipes.removeAll {
            $0.presetRaw == recipe.presetRaw
            && $0.grain == recipe.grain
            && $0.halation == recipe.halation
            && $0.aspectRaw == recipe.aspectRaw
        }
        recipes.insert(recipe, at: 0)
        if recipes.count > 8 {
            recipes = Array(recipes.prefix(8))
        }
        persist()
    }

    func delete(_ id: UUID) {
        recipes.removeAll { $0.id == id }
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([ShotRecipe].self, from: data) else {
            return
        }
        recipes = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(recipes) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

struct FilmPopoverOverlay: View {
    @Binding var selectedPreset: FilmPreset
    @Binding var grainEnabled: Bool
    @Binding var halationEnabled: Bool
    let currentAspect: AspectPreset
    let anchorRect: CGRect?
    let containerSize: CGSize
    let onApplyRecipe: (ShotRecipe) -> Void
    let onDismiss: () -> Void

    @State private var recipeStore = ShotRecipeStore.shared
    private let frameYellow = EditorialPalette.frameYellow
    private let popoverWidth: CGFloat = 256
    @State private var popoverSize: CGSize = CGSize(width: 248, height: 220)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: onDismiss) {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss Film Looks")
            .accessibilityIdentifier("dismiss_film_popover")

            VStack(alignment: .leading, spacing: 10) {
                Text("Film Look")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))

                FlowWrapPresets(selected: $selectedPreset, accent: frameYellow)

                Divider().overlay(Color.white.opacity(0.15))

                HStack(spacing: 8) {
                    TogglePill(title: "Grain", isOn: $grainEnabled, accent: frameYellow)
                    TogglePill(title: "Halation", isOn: $halationEnabled, accent: frameYellow)
                }

                Divider().overlay(Color.white.opacity(0.15))

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Shot Recipes")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        Spacer()
                        Button("+ Save Current") {
                            recipeStore.saveCurrent(
                                preset: selectedPreset,
                                grain: grainEnabled,
                                halation: halationEnabled,
                                aspect: currentAspect
                            )
                        }
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(frameYellow, in: Capsule())
                        .buttonStyle(.plain)
                    }

                    if recipeStore.recipes.isEmpty {
                        Text("Save your favorite look + grain + aspect for 1-tap shooting.")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.45))
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(recipeStore.recipes) { recipe in
                                    HStack(spacing: 4) {
                                        Button(recipe.name) {
                                            onApplyRecipe(recipe)
                                            onDismiss()
                                        }
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .buttonStyle(.plain)

                                        Button {
                                            recipeStore.delete(recipe.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 8.5, weight: .bold))
                                                .foregroundStyle(.white.opacity(0.6))
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Delete \(recipe.name)")
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(Color.white.opacity(0.12), in: Capsule())
                                }
                            }
                        }
                    }
                }
            }
            .padding(12)
            .frame(width: popoverWidth)
            .background(Color(white: 0.11).opacity(0.96), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
            )
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                popoverSize = newSize
            }
            .position(resolvedCenter)
        }
    }

    private var resolvedCenter: CGPoint {
        let halfW = popoverSize.width * 0.5
        let halfH = popoverSize.height * 0.5
        let margin: CGFloat = 12
        guard let anchorRect else {
            return CGPoint(
                x: max(halfW + margin, containerSize.width - halfW - 18),
                y: max(halfH + margin, containerSize.height - halfH - 180)
            )
        }
        let maxCenterX = max(halfW + margin, containerSize.width - halfW - margin)
        let desiredX = anchorRect.maxX - halfW
        let x = min(max(desiredX, halfW + margin), maxCenterX)
        let desiredY = anchorRect.minY - 12 - halfH
        let y = max(halfH + margin, desiredY)
        return CGPoint(x: x, y: y)
    }
}

private struct FlowWrapPresets: View {
    @Binding var selected: FilmPreset
    let accent: Color

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(FilmPreset.allCases) { preset in
                let active = selected == preset
                Button {
                    selected = preset
                } label: {
                    Text(preset.displayName)
                        .font(.system(size: 11, weight: active ? .bold : .medium))
                        .foregroundStyle(active ? .black : .white)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(active ? accent : Color.white.opacity(0.12))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
        .frame(maxHeight: 168)
    }
}

private struct TogglePill: View {
    let title: String
    @Binding var isOn: Bool
    let accent: Color

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Text("\(title): \(isOn ? "On" : "Off")")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isOn ? .black : .white.opacity(0.85))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isOn ? accent : Color.white.opacity(0.12))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
