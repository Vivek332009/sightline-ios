import SwiftUI
import VivekcamCore

public enum SightlineSetupStyle: String, CaseIterable, Identifiable, Sendable {
    case quick = "Quick & Effortless"
    case creator = "Solo Creator & Tripod"
    case editorial = "Editorial & Film Looks"
    case raw = "Raw Photographer"

    public var id: String { rawValue }

    var tapeLabel: String {
        switch self {
        case .quick: return "INSTINCT"
        case .creator: return "HANDS-FREE"
        case .editorial: return "CINEMA"
        case .raw: return "PURE OPTICS"
        }
    }

    var tapeColor: Color {
        switch self {
        case .quick: return EditorialPalette.frameYellow
        case .creator: return Color(red: 0.98, green: 0.80, blue: 0.84)
        case .editorial: return Color(red: 0.96, green: 0.86, blue: 0.68)
        case .raw: return Color(red: 0.82, green: 0.90, blue: 0.98)
        }
    }

    var previewAssetName: String {
        switch self {
        case .quick: return "OnboardingStyleQuick"
        case .creator: return "OnboardingStyleCreator"
        case .editorial: return "OnboardingStyleEditorial"
        case .raw: return "OnboardingStyleRaw"
        }
    }

    var subtitle: String {
        switch self {
        case .quick: return "Scan, align the crosshair, and snap clean shots in seconds."
        case .creator: return "3s timer, 3-shot burst, and Glow fill light ready to go."
        case .editorial: return "Starts Clean with Pro exposure HUD — toggle film looks & halation anytime."
        case .raw: return "Live horizon level, Pro HUD, and RAW capture on supported iPhones."
        }
    }

    var defaultLookLabel: String {
        self == .raw ? "Clean (No Filter) · RAW if supported" : "Clean (No Filter)"
    }

    var timerLabel: String {
        self == .creator ? "3s · 3× Burst" : "Instant Shutter"
    }
}

/// Editorial onboarding featuring full-bleed photography, interactive Before/After split slider,
/// live Glow rim swatches, and a Sightline Kit summary.
public struct SightlineOnboardingView: View {
    public let onComplete: (SightlineSetupStyle) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    @State private var selectedStyle: SightlineSetupStyle = .editorial
    @State private var selectedOccasion: String = "Golden Hour"
    @State private var featurePage = 0
    @State private var reticlePulse = false
    @State private var splitFraction: CGFloat = 0.52
    @State private var demoGlowIndex = 0
    @State private var selectionTick = 0
    @State private var impactTick = 0

    private let bg = Color(red: 0.05, green: 0.05, blue: 0.06)
    private let cardBg = Color(red: 0.11, green: 0.10, blue: 0.11)
    private let cream = Color(red: 0.97, green: 0.96, blue: 0.94)
    private let maroon = EditorialPalette.maroon
    private let yellow = EditorialPalette.frameYellow
    private let occasions = ["City Walk", "Golden Hour", "Night Out", "Travel", "Daily"]
    private let filmLookPills = ["1 Clean", "2 Warm Gold", "3 Cine Cool", "4 Soft Pastel", "5 B&W Classic"]

    private var isCreamStage: Bool { step == 4 }

    private let demoGlowSwatches: [(name: String, color: Color)] = [
        ("Coral", Color(red: 0.92, green: 0.25, blue: 0.26)),
        ("Blush", Color(red: 1.0, green: 0.72, blue: 0.78)),
        ("Peach", Color(red: 1.0, green: 0.80, blue: 0.56)),
        ("Sky", Color(red: 0.68, green: 0.84, blue: 1.0)),
        ("White", .white)
    ]

    public init(onComplete: @escaping (SightlineSetupStyle) -> Void) {
        self.onComplete = onComplete
    }

    public var body: some View {
        ZStack {
            (isCreamStage ? cream : bg).ignoresSafeArea()

            if step == 0 {
                fullBleedHeroBackdrop
                    .ignoresSafeArea()
                    .transition(.opacity)
            }

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                if step > 0 {
                    stepProgressBar
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                }

                Group {
                    switch step {
                    case 0: heroOverlayContent
                    case 1: contactSheetStep
                    case 2: styleStep
                    case 3: showcaseStep
                    default: creamRecapStep
                    }
                }
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .opacity.combined(with: .move(edge: .trailing)),
                    removal: .opacity.combined(with: .move(edge: .leading))
                ))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                ctaButton
                    .padding(.horizontal, 22)
                    .padding(.bottom, 18)
            }
        }
        .preferredColorScheme(isCreamStage ? .light : .dark)
        .sensoryFeedback(.selection, trigger: selectionTick)
        .sensoryFeedback(.impact(weight: .light), trigger: impactTick)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                reticlePulse = true
            }
        }
    }

    private var fullBleedHeroBackdrop: some View {
        GeometryReader { geo in
            ZStack {
                Image("OnboardingHero")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .accessibilityHidden(true)

                LinearGradient(
                    colors: [
                        Color.black.opacity(0.55),
                        Color.black.opacity(0.08),
                        Color.black.opacity(0.28),
                        Color.black.opacity(0.92)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("✦ PORTRAIT · BEST MATCH")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(yellow, in: Capsule())

                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(yellow, lineWidth: 2)
                        .frame(width: 112, height: 124)
                        .overlay(alignment: .bottomTrailing) {
                            Circle()
                                .fill(yellow)
                                .frame(width: 11, height: 11)
                                .offset(x: 4.5, y: 4.5)
                        }
                        .scaleEffect((reticlePulse && !reduceMotion) ? 1.03 : 0.98)
                }
                .position(x: geo.size.width * 0.52, y: geo.size.height * 0.42)
                .accessibilityHidden(true)
            }
        }
    }

    private var topBar: some View {
        let inkColor = isCreamStage ? maroon : cream
        return ZStack {
            Text("sightline")
                .font(.system(size: 21, weight: .bold, design: .serif))
                .italic()
                .foregroundStyle(inkColor)
                .shadow(color: isCreamStage ? .clear : .black.opacity(0.45), radius: 6)
                .accessibilityAddTraits(.isHeader)

            HStack {
                if step > 0 {
                    Button {
                        selectionTick += 1
                        if reduceMotion {
                            step -= 1
                        } else {
                            withAnimation(.easeInOut(duration: 0.24)) {
                                step -= 1
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(inkColor)
                            .frame(width: 36, height: 36)
                            .background((isCreamStage ? maroon.opacity(0.08) : Color.white.opacity(0.14)), in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }

                Spacer()

                Button {
                    onComplete(selectedStyle)
                } label: {
                    Text("Skip")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(inkColor.opacity(0.8))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Skip onboarding")
            }
        }
    }

    private var stepProgressBar: some View {
        HStack(spacing: 6) {
            ForEach(0..<5, id: \.self) { idx in
                Capsule()
                    .fill(
                        idx <= step
                            ? (isCreamStage ? maroon : cream)
                            : (isCreamStage ? maroon.opacity(0.16) : Color.white.opacity(0.16))
                    )
                    .frame(height: 3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Onboarding progress")
        .accessibilityValue("Step \(step + 1) of 5")
    }

    // MARK: - Step 0: Full-Bleed Editorial Hero

    private var heroOverlayContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer()

            pillTag("ON-DEVICE AI OPTICS")

            Text("One frame.\n\(Text("Zero").italic()) guesswork.")
                .font(.system(.largeTitle, design: .serif, weight: .bold))
                .foregroundStyle(cream)

            Text("Shoot wide, let Sightline lock your strongest composition, and zoom straight into crisp detail.")
                .font(.subheadline)
                .foregroundStyle(cream.opacity(0.84))
                .lineSpacing(3)
                .padding(.bottom, 10)
        }
        .padding(.horizontal, 22)
    }

    // MARK: - Step 1: 35mm Film Contact Sheet Hook

    private var contactSheetStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 4)

            pillTag("ROLL 01 · 36 EXP")

            Text("Stop shooting 30\n\(Text("almost-good").italic()) takes.")
                .font(.system(size: 31, weight: .bold, design: .serif))
                .foregroundStyle(cream)

            Text("Sightline reads faces, light, and horizon from your wide lens — so you nail the keeper on frame one.")
                .font(.system(size: 14))
                .foregroundStyle(cream.opacity(0.72))

            contactSheetGrid
                .padding(.top, 4)

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 22)
    }

    private var contactSheetGrid: some View {
        let frames: [(num: String, asset: String, isBest: Bool, scale: CGFloat, offsetY: CGFloat)] = [
            ("01", "OnboardingContact1", false, 1.05, -6),
            ("02", "OnboardingContact2", false, 1.15, 8),
            ("03", "OnboardingContact3", false, 1.08, -4),
            ("04", "OnboardingContact4", true, 1.0, 0),
            ("05", "OnboardingContact5", false, 1.12, 6),
            ("06", "OnboardingContact6", false, 1.06, -8)
        ]

        return VStack(spacing: 8) {
            HStack {
                Text("SIGHTLINE 400 · CONTACT SHEET")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(cream.opacity(0.6))
                Spacer()
                Text("FRAME #04 PICKED")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(yellow)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(frames, id: \.num) { item in
                    ZStack(alignment: .topLeading) {
                        Image(item.asset)
                            .resizable()
                            .scaledToFill()
                            .scaleEffect(item.scale)
                            .offset(y: item.offsetY)
                            .frame(height: 112)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .opacity(item.isBest ? 1.0 : 0.42)
                            .saturation(item.isBest ? 1.08 : 0.45)
                            .accessibilityHidden(true)

                        Text(item.num)
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                            .padding(5)

                        if item.isBest {
                            VStack {
                                Spacer()
                                Text("✦ BEST FRAME")
                                    .font(.system(size: 8, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(yellow, in: Capsule())
                                    .frame(maxWidth: .infinity)
                                    .padding(.bottom, 6)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(item.isBest ? yellow : Color.white.opacity(0.14), lineWidth: item.isBest ? 2.2 : 1)
                    )
                }
            }
        }
        .padding(12)
        .background(cardBg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.1), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sample contact sheet showing Sightline selecting frame 4 as the best frame")
    }

    // MARK: - Step 2: Visual Profile Selector + Occasions

    private var styleStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("How do you \(Text("frame").italic()) the world?")
                        .font(.system(size: 30, weight: .bold, design: .serif))
                        .foregroundStyle(cream)

                    Text("Pick a starting profile — Sightline tunes your timer & HUD automatically while always starting Clean (No Filter).")
                        .font(.system(size: 13.5))
                        .foregroundStyle(cream.opacity(0.68))
                }
                .padding(.top, 14)

                VStack(alignment: .leading, spacing: 6) {
                    Text("WHAT'S COMING UP?")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(cream.opacity(0.55))

                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(occasions, id: \.self) { occasion in
                                let active = selectedOccasion == occasion
                                Button {
                                    selectionTick += 1
                                    selectedOccasion = occasion
                                } label: {
                                    Text(occasion)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(active ? .black : cream.opacity(0.85))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(active ? yellow : cardBg, in: Capsule())
                                        .overlay(
                                            Capsule().stroke(active ? yellow : Color.white.opacity(0.14), lineWidth: 1)
                                        )
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(active ? .isSelected : [])
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }

                VStack(spacing: 14) {
                    ForEach(SightlineSetupStyle.allCases) { option in
                        let isSelected = selectedStyle == option
                        Button {
                            selectionTick += 1
                            if reduceMotion {
                                selectedStyle = option
                            } else {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    selectedStyle = option
                                }
                            }
                        } label: {
                            ZStack(alignment: .topLeading) {
                                HStack(spacing: 12) {
                                    Image(option.previewAssetName)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 52, height: 64)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .accessibilityHidden(true)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(option.rawValue)
                                            .font(.system(size: 15.5, weight: .bold))
                                            .foregroundStyle(cream)
                                        Text(option.subtitle)
                                            .font(.system(size: 12))
                                            .foregroundStyle(cream.opacity(0.68))
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 4)
                                    Circle()
                                        .fill(isSelected ? yellow : Color.clear)
                                        .frame(width: 22, height: 22)
                                        .overlay(
                                            Circle()
                                                .stroke(isSelected ? yellow : Color.white.opacity(0.28), lineWidth: 1.5)
                                        )
                                }
                                .padding(.horizontal, 14)
                                .padding(.top, 18)
                                .padding(.bottom, 13)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(cardBg)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .stroke(isSelected ? cream : Color.white.opacity(0.08), lineWidth: isSelected ? 1.8 : 1)
                                        )
                                )

                                Text(option.tapeLabel)
                                    .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(option.tapeColor)
                                    .rotationEffect(.degrees(-1.8))
                                    .offset(x: 12, y: -9)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Step 3: Interactive Feature Showcase

    private var showcaseStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            TabView(selection: $featurePage) {
                aiScanMockupCard
                    .tag(0)
                splitCompareMockupCard
                    .tag(1)
                glowStudioMockupCard
                    .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxHeight: .infinity)

            HStack(spacing: 6) {
                Spacer()
                ForEach(0..<3, id: \.self) { idx in
                    Capsule()
                        .fill(idx == featurePage ? cream : Color.white.opacity(0.24))
                        .frame(width: idx == featurePage ? 22 : 7, height: 6)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: featurePage)
                }
                Spacer()
            }
            .padding(.bottom, 6)
            .accessibilityHidden(true)
        }
    }

    private var aiScanMockupCard: some View {
        LiveAICropPreviewCard(
            assetName: "OnboardingEditorial",
            yellow: yellow,
            cream: cream,
            reduceMotion: reduceMotion
        )
        .padding(.horizontal, 22)
    }

    private var splitCompareMockupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            GeometryReader { geo in
                let lineX = geo.size.width * splitFraction
                ZStack {
                    Image("OnboardingSplit")
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: 295)
                        .clipped()
                        .saturation(1.18)
                        .contrast(1.12)
                        .accessibilityHidden(true)

                    Image("OnboardingSplit")
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: 295)
                        .clipped()
                        .saturation(0.75)
                        .contrast(0.92)
                        .mask {
                            HStack(spacing: 0) {
                                Rectangle()
                                    .frame(width: max(0, lineX))
                                Spacer(minLength: 0)
                            }
                        }
                        .accessibilityHidden(true)

                    HStack {
                        Text("CLEAN")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.55), in: Capsule())
                        Spacer()
                        Text("WARM GOLD")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(yellow, in: Capsule())
                    }
                    .padding(.horizontal, 12)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 12)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                    // Scoped drag handle so swiping elsewhere still pages the TabView smoothly.
                    ZStack {
                        Rectangle()
                            .fill(cream)
                            .frame(width: 2, height: 295)

                        Circle()
                            .fill(cream)
                            .frame(width: 30, height: 30)
                            .overlay(
                                Image(systemName: "arrow.left.and.right")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(maroon)
                            )
                            .shadow(color: .black.opacity(0.45), radius: 5)
                    }
                    .frame(width: 48, height: 295)
                    .contentShape(Rectangle())
                    .position(x: lineX, y: 147.5)
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("splitCard"))
                            .onChanged { value in
                                splitFraction = min(max(value.location.x / max(geo.size.width, 1), 0.12), 0.88)
                            }
                    )
                    .accessibilityElement()
                    .accessibilityLabel("Comparison slider")
                    .accessibilityValue("\(Int((splitFraction * 100).rounded())) percent clean")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: splitFraction = min(splitFraction + 0.1, 0.88)
                        case .decrement: splitFraction = max(splitFraction - 0.1, 0.12)
                        @unknown default: break
                        }
                    }
                }
                .coordinateSpace(name: "splitCard")
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )
            }
            .frame(height: 295)
            .padding(.top, 8)

            pillTag("02 · DARKROOM & SPECS BAR · DRAG HANDLE")

            Text("Film looks & \(Text("EXIF").italic()) prints.")
                .font(.system(size: 27, weight: .bold, design: .serif))
                .foregroundStyle(cream)

            Text("Drag the handle to compare looks — then export with an EXIF Specs Bar or 3-second wide-to-zoom Reveal video.")
                .font(.system(size: 13.5))
                .foregroundStyle(cream.opacity(0.72))
        }
        .padding(.horizontal, 22)
    }

    private var glowStudioMockupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(demoGlowSwatches[demoGlowIndex].color)

                VStack(spacing: 10) {
                    Image("OnboardingGlow")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 146, height: 184)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: .black.opacity(0.32), radius: 10, y: 4)
                        .accessibilityHidden(true)

                    HStack(spacing: 0) {
                        ForEach(demoGlowSwatches.indices, id: \.self) { idx in
                            let isSelected = idx == demoGlowIndex
                            Button {
                                selectionTick += 1
                                if reduceMotion {
                                    demoGlowIndex = idx
                                } else {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        demoGlowIndex = idx
                                    }
                                }
                            } label: {
                                Circle()
                                    .fill(demoGlowSwatches[idx].color)
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        Circle()
                                            .stroke(isSelected ? Color.black : Color.black.opacity(0.25), lineWidth: isSelected ? 2.5 : 1)
                                    )
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Preview glow color \(demoGlowSwatches[idx].name)")
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 6)
                    .background(Color.white.opacity(0.82), in: Capsule())
                }
            }
            .frame(height: 295)
            .padding(.top, 8)

            pillTag("03 · GLOW STUDIO LIGHT · TAP SWATCHES")

            Text("Your screen is \(Text("the").italic()) light.")
                .font(.system(size: 27, weight: .bold, design: .serif))
                .foregroundStyle(cream)

            Text("Turn your iPhone display into a soft color-tuned fill light for crisp low-light selfies without harsh flash.")
                .font(.system(size: 13.5))
                .foregroundStyle(cream.opacity(0.72))
        }
        .padding(.horizontal, 22)
    }

    // MARK: - Step 4: Studio Cream Recap + Film Looks Strip

    private var creamRecapStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("YOUR SIGHTLINE KIT")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(maroon.opacity(0.72))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(maroon.opacity(0.08), in: Capsule())
                    .padding(.top, 10)

                Text("Ready in your \(Text("pocket.").italic())")
                    .font(.system(size: 30, weight: .bold, design: .serif))
                    .foregroundStyle(maroon)

                VStack(spacing: 0) {
                    creamSpecRow("PROFILE", value: selectedStyle.rawValue)
                    Divider().overlay(maroon.opacity(0.10))
                    creamSpecRow("OCCASION", value: selectedOccasion)
                    Divider().overlay(maroon.opacity(0.10))
                    creamSpecRow("STARTUP LENS", value: "Wide / Ultra-Wide (auto)")
                    Divider().overlay(maroon.opacity(0.10))
                    creamSpecRow("DEFAULT LOOK", value: selectedStyle.defaultLookLabel)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(maroon.opacity(0.10), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 8) {
                    Text("5 FILM LOOKS INCLUDED")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(maroon.opacity(0.65))

                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(filmLookPills, id: \.self) { pill in
                                Text(pill)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(maroon)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(Color.white, in: Capsule())
                                    .overlay(Capsule().stroke(maroon.opacity(0.14), lineWidth: 1))
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }

                VStack(spacing: 8) {
                    creamFeatureRow(icon: "viewfinder", title: "Live AI Framing", detail: "On-device Vision scan & framing tips")
                    creamFeatureRow(icon: "rectangle.split.2x1", title: "Darkroom Split & Copy", detail: "Drag to compare & paste looks")
                    creamFeatureRow(icon: "film", title: "EXIF Print & 3s Reveal", detail: "Specs Bar export + wide-to-zoom video")
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func creamSpecRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(1.0)
                .foregroundStyle(maroon.opacity(0.55))
            Spacer()
            Text(value)
                .font(.system(size: 13.5, weight: .semibold, design: .serif))
                .italic()
                .foregroundStyle(maroon)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 10)
    }

    private func creamFeatureRow(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(maroon)
                .frame(width: 34, height: 34)
                .background(maroon.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(maroon)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(maroon.opacity(0.68))
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(maroon.opacity(0.08), lineWidth: 1)
        )
    }

    private func pillTag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .tracking(1.2)
            .foregroundStyle(cream.opacity(0.90))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.14), in: Capsule())
    }

    private var ctaButton: some View {
        Button {
            impactTick += 1
            if step == 3 && featurePage < 2 {
                if reduceMotion {
                    featurePage += 1
                } else {
                    withAnimation(.easeInOut(duration: 0.24)) {
                        featurePage += 1
                    }
                }
            } else if step < 4 {
                if reduceMotion {
                    step += 1
                } else {
                    withAnimation(.easeInOut(duration: 0.24)) {
                        step += 1
                    }
                }
            } else {
                onComplete(selectedStyle)
            }
        } label: {
            Text(ctaTitle)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(isCreamStage ? cream : maroon)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(isCreamStage ? maroon : cream, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var ctaTitle: String {
        switch step {
        case 0: return "Personalize Sightline"
        case 1: return "See How It Works"
        case 2: return "Continue"
        case 3: return featurePage < 2 ? "Next Feature" : "See My Setup"
        default: return "Open Sightline"
        }
    }
}

private struct LiveAICropPreviewCard: View {
    let assetName: String
    let yellow: Color
    let cream: Color
    let reduceMotion: Bool

    @State private var startDate = Date()

    private let stepTitles = ["Scan wide", "Line up", "Zoom & shoot"]

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let elapsed = reduceMotion ? 2.2 : context.date.timeIntervalSince(startDate).truncatingRemainder(dividingBy: 4.5)
            // Phases:
            // 0.0..<1.2: Step 0 — Wide 0.5x scan sweep
            // 1.2..<2.5: Step 1 — AI Director lock + crosshair align
            // 2.5..<4.1: Step 2 — Optical crop-to-zoom (2.4x) + captured
            // 4.1..<4.5: Smooth reset back to wide
            let activeStep: Int = {
                if elapsed < 1.2 { return 0 }
                if elapsed < 2.5 { return 1 }
                return 2
            }()
            let scanProgress = min(max(elapsed / 1.15, 0), 1)
            let isScanning = elapsed < 1.2
            let alignProgress = min(max((elapsed - 1.2) / 1.0, 0), 1)
            let zoomProgress: CGFloat = {
                if elapsed < 2.5 { return 0 }
                if elapsed < 3.6 { return min(max((elapsed - 2.5) / 0.7, 0), 1) }
                if elapsed < 4.1 { return 1 }
                return max(0, 1 - (elapsed - 4.1) / 0.4)
            }()
            let imageScale = 1.0 + zoomProgress * 0.72
            let zoomText = String(format: "%.1f×", 0.5 + zoomProgress * 1.9)
            let isCaptured = elapsed >= 3.2 && elapsed < 4.1

            VStack(alignment: .leading, spacing: 12) {
                // Centered iPhone Device Mockup + Floating Feature Card
                ZStack {
                    ZStack(alignment: .top) {
                        GeometryReader { geo in
                            let startCenter = CGPoint(x: geo.size.width * 0.40, y: geo.size.height * 0.54)
                            let target = CGPoint(x: geo.size.width * 0.54, y: geo.size.height * 0.44)
                            let currentCrosshair = CGPoint(
                                x: startCenter.x + (target.x - startCenter.x) * alignProgress,
                                y: startCenter.y + (target.y - startCenter.y) * alignProgress
                            )

                            ZStack {
                                Image(assetName)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .scaleEffect(imageScale, anchor: UnitPoint(x: 0.54, y: 0.44))
                                    .clipped()

                                if isScanning {
                                    Rectangle()
                                        .fill(
                                            LinearGradient(
                                                colors: [.clear, yellow.opacity(0.45), .clear],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .frame(height: 32)
                                        .offset(y: -geo.size.height * 0.45 + geo.size.height * 0.9 * scanProgress)
                                }

                                if !isScanning && zoomProgress < 0.3 {
                                    Path { p in
                                        p.move(to: currentCrosshair)
                                        p.addLine(to: target)
                                    }
                                    .stroke(yellow.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))

                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(yellow)
                                        .position(currentCrosshair)
                                }

                                if !isScanning {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(isCaptured ? "✦ CAPTURED ✓" : "✦ PORTRAIT")
                                            .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(yellow, in: Capsule())
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(yellow, lineWidth: 1.8)
                                            .frame(width: 76, height: 96)
                                    }
                                    .scaleEffect(1.0 + zoomProgress * 0.14)
                                    .opacity(Double(1.0 - zoomProgress * 0.35))
                                    .position(x: target.x, y: target.y - 10)
                                }
                            }
                        }

                        // iPhone Top Chrome inside screen
                        VStack(spacing: 6) {
                            Capsule()
                                .fill(Color.black)
                                .frame(width: 58, height: 15)
                                .padding(.top, 7)

                            HStack {
                                Text("sightline")
                                    .font(.system(size: 11, weight: .bold, design: .serif))
                                    .italic()
                                    .foregroundStyle(.white)
                                Spacer()
                                Text(zoomText)
                                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(yellow, in: Capsule())
                            }
                            .padding(.horizontal, 12)

                            Text(coachingLabel(elapsed: elapsed))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(Color.black.opacity(0.68), in: Capsule())

                            Spacer()
                        }
                    }
                    .frame(width: 210, height: 282)
                    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .stroke(Color.white.opacity(0.24), lineWidth: 3)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 18, y: 8)

                    // Floating tilted detail card on the right
                    VStack(alignment: .leading, spacing: 5) {
                        Image(assetName)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 78, height: 74)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text("Best Match")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.black)
                        Text("AI Crop · \(zoomText)")
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.black.opacity(0.62))
                    }
                    .padding(7)
                    .background(cream, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.32), radius: 12, y: 6)
                    .rotationEffect(.degrees(4))
                    .offset(x: 110, y: 12)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 4)

                Text("01 · AI CROP-TO-ZOOM")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(yellow)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(yellow.opacity(0.14), in: Capsule())

                Text("Know it's good \(Text("before").italic()) you shoot.")
                    .font(.system(size: 27, weight: .bold, design: .serif))
                    .foregroundStyle(cream)

                Text("Sightline scans faces, light & horizon live — then guides your crosshair straight into the sharpest crop.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(cream.opacity(0.72))

                // Synced 1 · 2 · 3 Step Pills
                HStack(spacing: 6) {
                    ForEach(Array(stepTitles.enumerated()), id: \.offset) { idx, title in
                        let isActive = activeStep == idx
                        HStack(spacing: 5) {
                            Text("\(idx + 1)")
                                .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                                .foregroundStyle(isActive ? .white : cream.opacity(0.65))
                                .frame(width: 17, height: 17)
                                .background(
                                    isActive ? Color(red: 0.42, green: 0.11, blue: 0.16) : Color.white.opacity(0.14),
                                    in: Circle()
                                )
                            Text(title)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(isActive ? .black : cream.opacity(0.78))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            isActive ? yellow : Color.white.opacity(0.09),
                            in: Capsule()
                        )
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: activeStep)
                    }
                }
                .padding(.top, 2)
            }
            .accessibilityHidden(true)
        }
        .onAppear {
            startDate = Date()
        }
    }

    private func coachingLabel(elapsed: TimeInterval) -> String {
        if elapsed < 1.2 {
            return "Scanning wide 0.5×..."
        } else if elapsed < 2.2 {
            return "→ Move right · Level"
        } else if elapsed < 3.2 {
            return "Aligned · 2.4× ✓"
        } else {
            return "Keeper framed ✓"
        }
    }
}
