import SwiftUI

/// Subtle pro camera telemetry pill, mini live histogram, AE/AF Lock badge, and tap-to-focus + EV slider.
public struct ProCameraHUD: View {
    public let focalLengthMM: Int
    public let shutterText: String
    public let shutterSeconds: Double
    public let iso: Int
    public let exposureBias: Float
    public let histogram: [Float]
    public let isAEAFLocked: Bool
    public let isManualExposure: Bool
    public let minISO: Float
    public let maxISO: Float
    public let minShutterSeconds: Double
    public let maxShutterSeconds: Double
    public let showTelemetry: Bool
    public let focusPoint: CGPoint?
    public let onExposureChanged: (Float) -> Void
    public let onManualExposureChanged: (Float?, Double?) -> Void
    public let onUnlockAEAF: () -> Void

    private enum ProDialAxis {
        case iso
        case shutter
    }

    @State private var activeDial: ProDialAxis?
    @State private var rulerTick = 0

    private let frameYellow = Color(red: 1.0, green: 212.0 / 255.0, blue: 59.0 / 255.0)
    private let isoPresets: [Float] = [50, 64, 100, 125, 200, 400, 800, 1600, 3200]
    private let shutterPresets: [(label: String, seconds: Double)] = [
        ("1/2000", 1.0 / 2000.0),
        ("1/1000", 1.0 / 1000.0),
        ("1/500", 1.0 / 500.0),
        ("1/250", 1.0 / 250.0),
        ("1/125", 1.0 / 125.0),
        ("1/60", 1.0 / 60.0),
        ("1/30", 1.0 / 30.0),
        ("1/15", 1.0 / 15.0)
    ]

    public init(
        focalLengthMM: Int,
        shutterText: String,
        shutterSeconds: Double = 1.0 / 120.0,
        iso: Int,
        exposureBias: Float,
        histogram: [Float],
        isAEAFLocked: Bool,
        isManualExposure: Bool = false,
        minISO: Float = 32,
        maxISO: Float = 3200,
        minShutterSeconds: Double = 1.0 / 4000.0,
        maxShutterSeconds: Double = 0.5,
        showTelemetry: Bool,
        focusPoint: CGPoint?,
        onExposureChanged: @escaping (Float) -> Void,
        onManualExposureChanged: @escaping (Float?, Double?) -> Void = { _, _ in },
        onUnlockAEAF: @escaping () -> Void
    ) {
        self.focalLengthMM = focalLengthMM
        self.shutterText = shutterText
        self.shutterSeconds = shutterSeconds
        self.iso = iso
        self.exposureBias = exposureBias
        self.histogram = histogram
        self.isAEAFLocked = isAEAFLocked
        self.isManualExposure = isManualExposure
        self.minISO = minISO
        self.maxISO = maxISO
        self.minShutterSeconds = minShutterSeconds
        self.maxShutterSeconds = maxShutterSeconds
        self.showTelemetry = showTelemetry
        self.focusPoint = focusPoint
        self.onExposureChanged = onExposureChanged
        self.onManualExposureChanged = onManualExposureChanged
        self.onUnlockAEAF = onUnlockAEAF
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if showTelemetry {
                    VStack(spacing: 0) {
                        HStack {
                            Spacer()
                            MiniHistogramView(bins: histogram)
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 10)

                        Spacer()

                        bottomProControls
                            .padding(.horizontal, 14)
                            .padding(.bottom, 58)
                    }
                }

                if isAEAFLocked {
                    Button(action: onUnlockAEAF) {
                        Text("AE/AF LOCK")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(frameYellow, in: Capsule())
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: geo.size.width * 0.5, y: 20)
                }

                if let pt = focusPoint {
                    FocusExposureReticle(
                        point: CGPoint(
                            x: pt.x * geo.size.width,
                            y: pt.y * geo.size.height
                        ),
                        containerSize: geo.size,
                        exposureBias: exposureBias,
                        isLocked: isAEAFLocked,
                        accent: frameYellow,
                        onExposureChanged: onExposureChanged
                    )
                }
            }
        }
    }

    private var bottomProControls: some View {
        VStack(spacing: 8) {
            if let activeDial {
                tickRulerBar(for: activeDial)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            HStack(spacing: 16) {
                Button {
                    rulerTick += 1
                    withAnimation(.easeOut(duration: 0.16)) {
                        activeDial = nil
                    }
                    onUnlockAEAF()
                } label: {
                    Text("AUTO")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(!isManualExposure ? frameYellow : .white.opacity(0.62))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    rulerTick += 1
                    withAnimation(.easeOut(duration: 0.16)) {
                        activeDial = (activeDial == .shutter) ? nil : .shutter
                    }
                } label: {
                    Text(shutterText)
                        .font(.system(size: 11.5, weight: (activeDial == .shutter || isManualExposure) ? .bold : .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(activeDial == .shutter ? frameYellow : .white.opacity(0.92))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(activeDial == .shutter ? frameYellow.opacity(0.16) : Color.clear, in: Capsule())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    rulerTick += 1
                    withAnimation(.easeOut(duration: 0.16)) {
                        activeDial = (activeDial == .iso) ? nil : .iso
                    }
                } label: {
                    Text("ISO \(iso)")
                        .font(.system(size: 11.5, weight: (activeDial == .iso || isManualExposure) ? .bold : .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(activeDial == .iso ? frameYellow : .white.opacity(0.92))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(activeDial == .iso ? frameYellow.opacity(0.16) : Color.clear, in: Capsule())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Text("\(focalLengthMM)mm")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 12)
            .background(Color.black.opacity(0.42), in: Capsule())
        }
        .sensoryFeedback(.selection, trigger: rulerTick)
    }

    @ViewBuilder
    private func tickRulerBar(for axis: ProDialAxis) -> some View {
        let validISOs = isoPresets.filter { $0 >= minISO && $0 <= maxISO }
        let validShutters = shutterPresets.filter { $0.seconds >= minShutterSeconds && $0.seconds <= maxShutterSeconds }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                if axis == .iso {
                    ForEach(validISOs, id: \.self) { val in
                        let selected = isManualExposure && abs(Float(iso) - val) <= val * 0.25
                        Button {
                            rulerTick += 1
                            onManualExposureChanged(val, nil)
                        } label: {
                            VStack(spacing: 4) {
                                Rectangle()
                                    .fill(selected ? frameYellow : Color.white.opacity(0.45))
                                    .frame(width: selected ? 2 : 1, height: selected ? 14 : 9)
                                Text("\(Int(val))")
                                    .font(.system(size: 10, weight: selected ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(selected ? frameYellow : .white.opacity(0.68))
                            }
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    ForEach(validShutters, id: \.label) { preset in
                        let selected = isManualExposure && abs(shutterSeconds - preset.seconds) < preset.seconds * 0.25
                        Button {
                            rulerTick += 1
                            onManualExposureChanged(nil, preset.seconds)
                        } label: {
                            VStack(spacing: 4) {
                                Rectangle()
                                    .fill(selected ? frameYellow : Color.white.opacity(0.45))
                                    .frame(width: selected ? 2 : 1, height: selected ? 14 : 9)
                                Text(preset.label)
                                    .font(.system(size: 10, weight: selected ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(selected ? frameYellow : .white.opacity(0.68))
                            }
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .background(Color.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct MiniHistogramView: View {
    let bins: [Float]

    var body: some View {
        Canvas { context, size in
            let count = max(bins.count, 1)
            let spacing: CGFloat = 1.5
            let barWidth: CGFloat = 2
            let totalWidth = CGFloat(count) * barWidth + CGFloat(max(0, count - 1)) * spacing
            let startX = max(0, (size.width - totalWidth) * 0.5)
            for idx in bins.indices {
                let h = max(2, CGFloat(bins[idx]) * size.height)
                let x = startX + CGFloat(idx) * (barWidth + spacing)
                let rect = CGRect(x: x, y: size.height - h, width: barWidth, height: h)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 1),
                    with: .color(Color.white.opacity(0.82))
                )
            }
        }
        .frame(width: max(10, CGFloat(bins.count) * 3.5), height: 20)
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(height: 30)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct FocusExposureReticle: View {
    let point: CGPoint
    let containerSize: CGSize
    let exposureBias: Float
    let isLocked: Bool
    let accent: Color
    let onExposureChanged: (Float) -> Void

    @GestureState private var isDraggingEV = false
    @State private var evDragAnchor: Float?

    var body: some View {
        let minX: CGFloat = 50
        let maxX = max(minX, containerSize.width - 50)
        let clampedX = min(max(point.x, minX), maxX)
        let minY: CGFloat = 44
        let maxY = max(minY, containerSize.height - 44)
        let clampedY = min(max(point.y, minY), maxY)
        let sunYOffset = CGFloat(-exposureBias / 2.0) * 34.0

        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(accent, lineWidth: isLocked ? 2.2 : 1.6)
                .frame(width: 62, height: 62)
                .overlay(
                    Circle()
                        .fill(accent)
                        .frame(width: 4, height: 4)
                )

            ZStack {
                Capsule()
                    .fill(accent.opacity(0.35))
                    .frame(width: 2, height: 76)

                Image(systemName: "sun.max.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
                    .offset(y: sunYOffset)
                    .shadow(color: .black.opacity(0.6), radius: 2)
            }
            .frame(width: 44, height: 88)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Exposure Compensation")
            .accessibilityValue(String(format: "%+.1f EV", exposureBias))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    onExposureChanged(min(exposureBias + 0.5, 2.0))
                case .decrement:
                    onExposureChanged(max(exposureBias - 0.5, -2.0))
                @unknown default:
                    break
                }
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .updating($isDraggingEV) { _, state, _ in
                        state = true
                    }
                    .onChanged { value in
                        let start = evDragAnchor ?? exposureBias
                        if evDragAnchor == nil {
                            evDragAnchor = start
                        }
                        let deltaEV = Float(-value.translation.height / 45.0)
                        onExposureChanged(min(max(start + deltaEV, -2.0), 2.0))
                    }
                    .onEnded { _ in
                        evDragAnchor = nil
                    }
            )
            .onChange(of: isDraggingEV) { _, dragging in
                if !dragging {
                    evDragAnchor = nil
                }
            }
        }
        .position(x: clampedX, y: clampedY)
    }
}
