import SwiftUI
import UIKit
import VivekcamCore

/// Interactive rounded yellow box with:
/// - Smooth left-edge unfold animation when staged by `✨`
/// - Drag-to-move box + drag bottom-right circular dot handle to resize
/// - Lock flash pulse on finger release + gyro-tracked `+` crosshair & dashed guide line
/// - Green center focus reticle when hardware-zoomed
public struct FramingOverlayView: View {
    @Binding public var framingState: FramingState
    public let lockScreenOffset: CGSize
    public let showLockGuide: Bool
    public let aiBadgeText: String?
    public let onLock: (CGRect) -> Void
    public let onAlignedTap: () -> Void
    public let onManualAdjust: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragStartPoint: CGPoint?
    @State private var activeGestureStartRect: CGRect?
    @State private var gestureMode: ActiveDragMode = .none
    @State private var didNotifyManualAdjust = false
    @State private var drawProgress: CGFloat = 1.0
    @State private var lockFlashOpacity: Double = 1.0
    @State private var badgeSize: CGSize = CGSize(width: 140, height: 22)

    private let frameYellow = EditorialPalette.frameYellow
    private let focusGreen = Color(red: 52.0 / 255.0, green: 211.0 / 255.0, blue: 102.0 / 255.0)

    private enum ActiveDragMode {
        case none
        case drawNew
        case moveBox
        case resizeBottomRight
    }

    public init(
        framingState: Binding<FramingState>,
        lockScreenOffset: CGSize = .zero,
        showLockGuide: Bool = true,
        aiBadgeText: String? = nil,
        onLock: @escaping (CGRect) -> Void = { _ in },
        onAlignedTap: @escaping () -> Void = {},
        onManualAdjust: @escaping () -> Void = {}
    ) {
        self._framingState = framingState
        self.lockScreenOffset = lockScreenOffset
        self.showLockGuide = showLockGuide
        self.aiBadgeText = aiBadgeText
        self.onLock = onLock
        self.onAlignedTap = onAlignedTap
        self.onManualAdjust = onManualAdjust
    }

    private var isDragEnabled: Bool {
        switch framingState.phase {
        case .idle, .sizing: return true
        case .locked, .zoomed: return false
        }
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .allowsHitTesting(isDragEnabled)
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { value in
                                handleDragChanged(value: value, containerSize: geo.size)
                            }
                            .onEnded { _ in
                                handleDragEnded()
                            },
                        including: isDragEnabled ? .all : .none
                    )

                switch framingState.phase {
                case .idle:
                    EmptyView()

                case .sizing(let normRect):
                    let pxRect = denormalize(normRect, in: geo.size, offset: .zero)
                    let animatedWidth = max(3, pxRect.width * drawProgress)
                    let animatedRect = CGRect(
                        x: pxRect.minX,
                        y: pxRect.minY,
                        width: animatedWidth,
                        height: pxRect.height
                    )

                    Button(action: lockCurrentSizingBox) {
                        RoundedYellowBox(
                            rect: animatedRect,
                            color: frameYellow,
                            showHandle: drawProgress > 0.85
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Lock framing box")
                    .accessibilityHint("Locks this crop and guides your aim to zoom in")
                    .position(x: animatedRect.midX, y: animatedRect.midY)

                    if let aiBadgeText, drawProgress > 0.7 {
                        aiReasonPill(aiBadgeText, boxRect: pxRect, containerSize: geo.size)
                            .allowsHitTesting(false)
                    }

                case .locked(let normRect):
                    if showLockGuide {
                        let pxRect = denormalize(normRect, in: geo.size, offset: lockScreenOffset)
                        let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                        let target = CGPoint(x: pxRect.midX, y: pxRect.midY)

                        Path { p in
                            p.move(to: center)
                            p.addLine(to: target)
                        }
                        .stroke(frameYellow.opacity(0.9 * lockFlashOpacity), style: StrokeStyle(lineWidth: 1.75, dash: [5, 5]))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)

                        CrosshairPlus(color: frameYellow.opacity(lockFlashOpacity), size: 16, lineWidth: 2)
                            .position(center)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)

                        Button(action: onAlignedTap) {
                            RoundedYellowBox(
                                rect: pxRect,
                                color: frameYellow.opacity(lockFlashOpacity),
                                showHandle: false
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Zoom into locked frame")
                        .position(x: pxRect.midX, y: pxRect.midY)

                        if let aiBadgeText {
                            aiReasonPill(aiBadgeText, boxRect: pxRect, containerSize: geo.size)
                                .opacity(lockFlashOpacity)
                                .allowsHitTesting(false)
                        }
                    }

                case .zoomed:
                    let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                    CrosshairPlus(color: focusGreen, size: 14, lineWidth: 1.8)
                        .position(center)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: framingState.phase) { oldPhase, newPhase in
                if case .idle = oldPhase, case .sizing = newPhase, gestureMode == .none {
                    if reduceMotion {
                        drawProgress = 1.0
                    } else {
                        drawProgress = 0.04
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            drawProgress = 1.0
                        }
                    }
                } else if case .sizing = newPhase {
                    drawProgress = 1.0
                }
                if case .locked = newPhase {
                    playLockFlash()
                }
            }
        }
    }

    private func handleDragChanged(value: DragGesture.Value, containerSize: CGSize) {
        switch framingState.phase {
        case .locked, .zoomed:
            return

        case .idle:
            if !didNotifyManualAdjust {
                didNotifyManualAdjust = true
                onManualAdjust()
            }
            gestureMode = .drawNew
            let start = dragStartPoint ?? value.startLocation
            dragStartPoint = start
            let rect = CropGeometry.rectFromDrag(
                start: start,
                current: value.location,
                containerSize: containerSize,
                aspect: framingState.aspect
            )
            framingState.beginOrUpdateDrag(rect: rect)

        case .sizing(let currentRect):
            if gestureMode == .none {
                activeGestureStartRect = currentRect
                let pxRect = denormalize(currentRect, in: containerSize, offset: .zero)
                let handleCenter = CGPoint(x: pxRect.maxX, y: pxRect.maxY)
                let distToHandle = hypot(value.startLocation.x - handleCenter.x, value.startLocation.y - handleCenter.y)
                if distToHandle <= 38 {
                    gestureMode = .resizeBottomRight
                } else if pxRect.insetBy(dx: -12, dy: -12).contains(value.startLocation) {
                    gestureMode = .moveBox
                } else {
                    gestureMode = .drawNew
                    dragStartPoint = value.startLocation
                }
            }

            if !didNotifyManualAdjust {
                didNotifyManualAdjust = true
                onManualAdjust()
            }

            switch gestureMode {
            case .drawNew:
                let start = dragStartPoint ?? value.startLocation
                dragStartPoint = start
                let rect = CropGeometry.rectFromDrag(
                    start: start,
                    current: value.location,
                    containerSize: containerSize,
                    aspect: framingState.aspect
                )
                framingState.beginOrUpdateDrag(rect: rect)

            case .resizeBottomRight:
                let base = activeGestureStartRect ?? currentRect
                let resized = CropGeometry.resizeRect(
                    base,
                    handle: .bottomRight,
                    delta: value.translation,
                    containerSize: containerSize,
                    aspect: framingState.aspect
                )
                framingState.beginOrUpdateDrag(rect: resized)

            case .moveBox:
                let base = activeGestureStartRect ?? currentRect
                let dx = value.translation.width / max(containerSize.width, 1)
                let dy = value.translation.height / max(containerSize.height, 1)
                let moved = CropGeometry.clampedNormalizedRect(
                    CGRect(x: base.minX + dx, y: base.minY + dy, width: base.width, height: base.height),
                    containerAspect: max(containerSize.width, 1) / max(containerSize.height, 1),
                    targetAspect: framingState.aspect
                )
                framingState.beginOrUpdateDrag(rect: moved)

            case .none:
                break
            }
        }
    }

    private func handleDragEnded() {
        dragStartPoint = nil
        activeGestureStartRect = nil
        gestureMode = .none
        didNotifyManualAdjust = false
        lockCurrentSizingBox()
    }

    private func lockCurrentSizingBox() {
        guard case .sizing(let rect) = framingState.phase else { return }
        triggerLockHaptic()
        framingState.lock()
        onLock(rect)
    }

    private func playLockFlash() {
        guard !reduceMotion else {
            lockFlashOpacity = 1.0
            return
        }
        lockFlashOpacity = 0.25
        withAnimation(.easeOut(duration: 0.16)) {
            lockFlashOpacity = 1.0
        }
    }

    private func denormalize(_ rect: CGRect, in size: CGSize, offset: CGSize) -> CGRect {
        CGRect(
            x: (rect.minX + offset.width) * size.width,
            y: (rect.minY + offset.height) * size.height,
            width: rect.width * size.width,
            height: rect.height * size.height
        )
    }

    private func triggerLockHaptic() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred()
    }

    @ViewBuilder
    private func aiReasonPill(_ text: String, boxRect: CGRect, containerSize: CGSize) -> some View {
        let margin: CGFloat = 8
        let halfW = max(badgeSize.width * 0.5, 40)
        let halfH = max(badgeSize.height * 0.5, 12)
        let preferredX = boxRect.minX + halfW
        let clampedX = min(max(preferredX, halfW + margin), max(halfW + margin, containerSize.width - halfW - margin))
        let preferredY = boxRect.minY > (badgeSize.height + 12)
            ? (boxRect.minY - halfH - 6)
            : (boxRect.minY + halfH + 8)
        let clampedY = min(max(preferredY, halfH + margin), max(halfH + margin, containerSize.height - halfH - margin))

        Text(text)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(.black)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(frameYellow, in: Capsule())
            .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                badgeSize = newSize
            }
            .position(x: clampedX, y: clampedY)
    }
}

private struct RoundedYellowBox: View {
    let rect: CGRect
    let color: Color
    let showHandle: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(color, lineWidth: 2.5)

            if showHandle {
                Circle()
                    .fill(color)
                    .frame(width: 16, height: 16)
                    .overlay(
                        Circle()
                            .stroke(Color.black.opacity(0.85), lineWidth: 1.5)
                    )
                    .offset(x: 7, y: 7)
            }
        }
        .frame(width: max(rect.width, 1), height: max(rect.height, 1))
    }
}

private struct CrosshairPlus: View {
    let color: Color
    let size: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        Path { p in
            let half = size * 0.5
            p.move(to: CGPoint(x: 0, y: half))
            p.addLine(to: CGPoint(x: size, y: half))
            p.move(to: CGPoint(x: half, y: 0))
            p.addLine(to: CGPoint(x: half, y: size))
        }
        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .frame(width: size, height: size)
    }
}
