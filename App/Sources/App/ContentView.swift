import AVFoundation
import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UserNotifications
import VivekcamCore

/// Main camera experience blending editorial studio UI, pose/reference overlays,
/// hybrid Vision + gyro live coaching, Glow fill light, hardware shutter control, and crop-to-zoom.
public struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    @State private var cameraManager = CameraManager()
    @State private var motionTracker = MotionTracker()
    @State private var framingState = FramingState()
    @State private var scanCache = ScanCache()
    @State private var scanner = SceneScanner()

    // Studio Theme & Editorial Controls
    @AppStorage("studioThemeModeRaw") private var themeModeRaw = StudioThemeMode.obsidian.rawValue
    @State private var showLaunchSplash = true
    @AppStorage("mirrorFrontCamera") private var mirrorFrontCamera = true
    @AppStorage("hasCompletedOnboardingV2") private var hasCompletedOnboarding = false
    @AppStorage("didPromptFullPhotosAccess") private var didPromptFullPhotosAccess = false
    @AppStorage("showProHUD") private var showProHUD = false
    @State private var showOnboarding = false
    @AppStorage("showGrid") private var showGrid = true
    @State private var autoShootEnabled = false
    @State private var wasHorizonLevel = false

    // Film Look & Capture Options
    @AppStorage("selectedPresetRaw") private var selectedPresetRaw = FilmPreset.clean.rawValue
    @State private var grainEnabled = false
    @State private var halationEnabled = false
    @State private var showFilmPopover = false
    @State private var showOptionsPopover = false
    @State private var showAspectPopover = false

    // Timer & Hands-Free Session
    @AppStorage("timerSeconds") private var timerSeconds = 0
    @AppStorage("sessionTargetCount") private var sessionTargetCount = 1
    @State private var sessionShotIndex = 0
    @State private var countdownRemaining: Int?
    @State private var sessionShotCountBadge = 0

    // Reference Guide
    @State private var referencePickerItem: PhotosPickerItem?
    @State private var showReferencePicker = false
    @State private var referenceImage: UIImage?
    @State private var referenceCutoutImage: UIImage?
    @State private var useCutoutOnly = false
    @State private var referenceOpacity: Double = 0.45
    @State private var isGuideVisible = true
    @State private var referenceCutoutTask: Task<Void, Never>?

    // Glow Screen Fill Light
    @State private var isGlowActive = false
    @State private var glowBrightness: Double = 0.85
    @State private var glowColorIndex = 0
    private let glowSwatches: [GlowSwatch] = [
        GlowSwatch(id: 0, name: "Studio White", color: .white),
        GlowSwatch(id: 1, name: "Rose Petal", color: Color(red: 1.0, green: 0.72, blue: 0.78)),
        GlowSwatch(id: 2, name: "Warm Amber", color: Color(red: 1.0, green: 0.80, blue: 0.56)),
        GlowSwatch(id: 3, name: "Ruby Neon", color: Color(red: 0.96, green: 0.34, blue: 0.36)),
        GlowSwatch(id: 4, name: "Ice Blue", color: Color(red: 0.68, green: 0.84, blue: 1.0)),
        GlowSwatch(id: 5, name: "Mint Glow", color: Color(red: 0.70, green: 0.95, blue: 0.80))
    ]

    // Focus, Pinch, Live Reveal & Sheets
    @State private var focusPoint: CGPoint?
    @State private var lastTouchNorm: CGPoint?
    @State private var focusDismissTask: Task<Void, Never>?
    @State private var pinchStartZoom: CGFloat?
    @State private var isScanning = false
    @State private var isCapturing = false
    @State private var captureTask: Task<Void, Never>?
    @State private var flashTask: Task<Void, Never>?
    @State private var toastTask: Task<Void, Never>?
    @State private var didRunStartupPermissions = false
    @State private var showShutterFlash = false
    @State private var lastCapture: CapturedPhotoResult?
    @State private var lastCaptureThumb: UIImage?
    @State private var latestCaptureAssetID: String?
    @State private var lastLockedRectForReveal: CGRect?
    @State private var preZoomWideSnapshot: UIImage?
    @State private var lastVideoThumb: UIImage?
    @State private var latestLibraryThumb: UIImage?
    @State private var latestLibraryIsVideo = false
    @State private var savedToastText: String?
    @State private var flyingThumbImage: UIImage?
    @State private var isFlyingThumbAnimating = false
    @State private var photosDeniedBanner = false
    @State private var showPhotosPermissionPrompt = false
    @State private var isLimitedPhotosAccess = false
    @State private var showGallerySheet = false
    @State private var showImportSheet = false
    @State private var showImportPicker = false
    @State private var importPickerItem: PhotosPickerItem?
    @State private var alertMessage: String?
    @State private var autoShootTask: Task<Void, Never>?
    @State private var lockBaseZoom: CGFloat = 0.5

    private var themeMode: StudioThemeMode {
        StudioThemeMode(rawValue: themeModeRaw) ?? .obsidian
    }

    private var themeModeBinding: Binding<StudioThemeMode> {
        Binding(
            get: { StudioThemeMode(rawValue: themeModeRaw) ?? .obsidian },
            set: { themeModeRaw = $0.rawValue }
        )
    }

    private var selectedPreset: FilmPreset {
        FilmPreset(rawValue: selectedPresetRaw) ?? .clean
    }

    private var selectedPresetBinding: Binding<FilmPreset> {
        Binding(
            get: { FilmPreset(rawValue: selectedPresetRaw) ?? .clean },
            set: { selectedPresetRaw = $0.rawValue }
        )
    }

    private let frameYellow = EditorialPalette.frameYellow
    private let maroon = EditorialPalette.maroon

    private var palette: EditorialPalette {
        EditorialPalette(mode: themeMode)
    }

    private var isViewfinderActive: Bool {
        scenePhase == .active && !showImportSheet && !showGallerySheet && !showOnboarding
    }

    private var effectiveLockOffset: CGSize {
        cameraManager.trackedSubjectOffset ?? motionTracker.lockScreenOffset
    }

    public init() {}

    public var body: some View {
        lifecycleWrappedContent
            .sheet(isPresented: $showGallerySheet) {
                CameraGallerySheet(
                    latestSessionCapture: lastCapture,
                    latestCaptureAssetID: latestCaptureAssetID,
                    onAssetDeleted: { deletedID in
                        if deletedID == latestCaptureAssetID {
                            lastCapture = nil
                            latestCaptureAssetID = nil
                            lastVideoThumb = nil
                        }
                        Task { await refreshLatestLibraryThumbnail() }
                    }
                ) {
                    showImportSheet = true
                }
                .onDisappear {
                    Task { await refreshLatestLibraryThumbnail() }
                }
            }
            .sheet(isPresented: $showImportSheet, onDismiss: {
                importPickerItem = nil
                Task { await refreshLatestLibraryThumbnail() }
            }) {
                PhotoImportView(initialItem: importPickerItem)
            }
            .photosPicker(isPresented: $showImportPicker, selection: $importPickerItem, matching: .images)
            .onChange(of: importPickerItem) { _, newItem in
                if newItem != nil {
                    showImportSheet = true
                }
            }
            .fullScreenCover(isPresented: $showOnboarding) {
                SightlineOnboardingView { style in
                    applyOnboardingProfile(style)
                    hasCompletedOnboarding = true
                    showOnboarding = false
                    Task { await ensureStartupPermissions() }
                }
            }
            .photosPicker(isPresented: $showReferencePicker, selection: $referencePickerItem, matching: .images)
            .alert("Sightline", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                if let msg = alertMessage, msg.localizedCaseInsensitiveContains("permission") {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
            .alert("Allow Full Photos Access", isPresented: $showPhotosPermissionPrompt) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                if isLimitedPhotosAccess {
                    Button("Select More Photos") {
                        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                           let rootVC = scene.windows.first?.rootViewController {
                            PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: rootVC)
                        }
                    }
                }
                Button("Not Now", role: .cancel) {}
            } message: {
                Text("Enable Full Access in Settings → Sightline → Photos so all your photos & videos appear here and new shots save straight to Gallery. Once allowed, Sightline will never ask again.")
            }
    }

    private var lifecycleWrappedContent: some View {
        studioWithOrientationAndTracking
            .onChange(of: scenePhase) { oldPhase, newPhase in
                if oldPhase == .background && newPhase == .active {
                    refreshPhotosPermissionState()
                    Task { await refreshLatestLibraryThumbnail() }
                }
            }
            .onChange(of: cameraManager.authorizationStatus) { _, status in
                if status == .authorized && !showLaunchSplash && !showOnboarding {
                    Task { await ensureStartupPermissions() }
                }
            }
            .onChange(of: cameraManager.errorMessage) { _, err in
                if let err, !err.isEmpty {
                    alertMessage = err
                }
            }
            .onChange(of: showProHUD) { _, enabled in
                cameraManager.telemetryEnabled = enabled
            }
            .onChange(of: isViewfinderActive) { _, active in
                UIApplication.shared.isIdleTimerDisabled = active
                if active {
                    cameraManager.telemetryEnabled = showProHUD
                    cameraManager.start()
                    motionTracker.start()
                } else {
                    captureTask?.cancel()
                    captureTask = nil
                    cameraManager.stop()
                    motionTracker.stop()
                }
            }
            .onChange(of: referencePickerItem) { _, newItem in
                guard let newItem else { return }
                Task { await loadReferencePhoto(from: newItem) }
            }
            .onChange(of: effectiveLockOffset) { _, offset in
                guard case .locked(let rect) = framingState.phase else { return }
                let alignedX = rect.midX + offset.width
                let alignedY = rect.midY + offset.height
                let tolerance = max(0.065, rect.width * 0.28)
                if hypot(alignedX - 0.5, alignedY - 0.5) <= tolerance {
                    enterZoomedState(for: rect)
                }
            }
    }

    private var studioWithOrientationAndTracking: some View {
        mainStudioLayout
            .background(
                HardwareShutterInteractionView(
                    isEnabled: isViewfinderActive && !showLaunchSplash && cameraManager.isReady,
                    onTap: { Task { await handleShutterTap() } },
                    onHoldStart: { Task { await startHoldVideoRecording() } },
                    onHoldEnd: { Task { await finishHoldVideoRecording() } }
                )
                .allowsHitTesting(false)
            )
            .preferredColorScheme((themeMode == .cream || isGlowActive) ? .light : .dark)
            .onAppear {
                cameraManager.mirrorFrontCamera = mirrorFrontCamera
                UIApplication.shared.isIdleTimerDisabled = isViewfinderActive
                if isViewfinderActive {
                    cameraManager.start()
                    motionTracker.start()
                }
                refreshPhotosPermissionState()
                Task { await refreshLatestLibraryThumbnail() }
            }
            .onDisappear {
                autoShootTask?.cancel()
                autoShootTask = nil
                captureTask?.cancel()
                captureTask = nil
                focusDismissTask?.cancel()
                focusDismissTask = nil
                flashTask?.cancel()
                flashTask = nil
                toastTask?.cancel()
                toastTask = nil
                referenceCutoutTask?.cancel()
                referenceCutoutTask = nil
                UIApplication.shared.isIdleTimerDisabled = false
                cameraManager.stop()
                motionTracker.stop()
            }
            .onChange(of: mirrorFrontCamera) { _, newValue in
                cameraManager.mirrorFrontCamera = newValue
            }
            .onChange(of: motionTracker.horizonState) { _, state in
                let isLevel = (state == .level)
                if isLevel && !wasHorizonLevel && (framingState.phase == .idle || framingState.phase.lockedRect != nil) {
                    UISelectionFeedbackGenerator().selectionChanged()
                }
                wasHorizonLevel = isLevel
            }
    }

    private var mainStudioLayout: some View {
        ZStack {
            outerBackdrop
                .ignoresSafeArea()

            VStack(spacing: 0) {
                CameraTopBar(
                    aspectLabel: framingState.aspect.label,
                    supportsRAW: cameraManager.supportsRAW,
                    effectiveRAWActive: cameraManager.isEffectiveRAWActive,
                    preferRAWCapture: $cameraManager.preferRAWCapture,
                    palette: palette,
                    isGlowActive: isGlowActive,
                    autoShootEnabled: autoShootEnabled,
                    flashMode: cameraManager.flashMode,
                    isContinuousTorchOn: cameraManager.isContinuousTorchOn,
                    selectedPresetName: selectedPreset.displayName,
                    isFilmActive: selectedPreset != .clean || grainEnabled || halationEnabled,
                    showFilmPopover: $showFilmPopover,
                    showAspectPopover: $showAspectPopover,
                    showOptionsPopover: $showOptionsPopover,
                    hasReferenceImage: referenceImage != nil,
                    onCycleFlash: {
                        if cameraManager.isContinuousTorchOn {
                            cameraManager.isContinuousTorchOn = false
                            cameraManager.flashMode = .off
                        } else {
                            switch cameraManager.flashMode {
                            case .off: cameraManager.flashMode = .auto
                            case .auto: cameraManager.flashMode = .on
                            case .on:
                                cameraManager.flashMode = .off
                                cameraManager.isContinuousTorchOn = true
                            @unknown default: cameraManager.flashMode = .off
                            }
                        }
                    }
                )
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 4)

                ZStack {
                    viewfinderSection
                        .anchorPreference(key: ViewfinderAnchorKey.self, value: .bounds) { $0 }
                }
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .padding(.horizontal, isGlowActive ? 22 : 0)

                if isGlowActive {
                    GlowControlsBar(
                        isGlowActive: $isGlowActive,
                        glowBrightness: $glowBrightness,
                        glowColorIndex: $glowColorIndex,
                        swatches: glowSwatches,
                        maroon: maroon
                    )
                    .padding(.horizontal, 22)
                    .padding(.top, 12)
                } else {
                    guidanceLine
                        .padding(.top, 6)
                        .padding(.bottom, 2)

                    CameraToolDock(
                        palette: palette,
                        themeMode: themeMode,
                        timerSeconds: $timerSeconds,
                        sessionTargetCount: $sessionTargetCount,
                        isGlowActive: $isGlowActive,
                        onResetWide: {
                            resetFramingToWide(zoomTo: cameraManager.capabilities.hasUltraWide ? .zeroPointFive : .one)
                        },
                        onFlipCamera: {
                            framingState.reset()
                            motionTracker.clearLockAnchor()
                            cameraManager.stopSubjectTracking()
                            lastLockedRectForReveal = nil
                            preZoomWideSnapshot = nil
                            scanCache.invalidate()
                            cameraManager.toggleCameraPosition()
                        }
                    )
                    .padding(.horizontal, 18)
                }

                Spacer(minLength: 8)

                CameraShutterBar(
                    cornerThumb: lastVideoThumb ?? lastCaptureThumb ?? latestLibraryThumb,
                    cornerIsVideo: (lastVideoThumb != nil) || (lastCapture == nil && latestLibraryIsVideo),
                    themeMode: themeMode,
                    palette: palette,
                    sessionShotCountBadge: sessionShotCountBadge,
                    sessionShotIndex: sessionShotIndex,
                    sessionTargetCount: sessionTargetCount,
                    isRecordingVideo: cameraManager.isRecordingVideo,
                    isReady: cameraManager.isReady,
                    isCapturing: isCapturing,
                    isScanning: isScanning,
                    countdownRemaining: countdownRemaining,
                    timerSeconds: timerSeconds,
                    phase: framingState.phase,
                    onOpenGallery: { showGallerySheet = true },
                    onStartHoldRecording: { await startHoldVideoRecording() },
                    onFinishHoldRecording: { await finishHoldVideoRecording() },
                    onShutterTap: { await handleShutterTap() },
                    onCancelCountdown: {
                        captureTask?.cancel()
                        captureTask = nil
                    },
                    onScanTap: { await handleScanTap() },
                    onResetWide: {
                        resetFramingToWide(zoomTo: cameraManager.capabilities.hasUltraWide ? .zeroPointFive : .one)
                    }
                )
                .padding(.horizontal, 26)
                .padding(.bottom, 10)
            }

            if showLaunchSplash {
                LaunchSplashView(themeMode: themeMode) {
                    showLaunchSplash = false
                    if !hasCompletedOnboarding || ProcessInfo.processInfo.arguments.contains("-ReplayOnboarding") {
                        showOnboarding = true
                    } else {
                        Task { await ensureStartupPermissions() }
                    }
                }
                .transition(.opacity)
                .zIndex(50)
            }
        }
        .overlayPreferenceValue(FilmButtonAnchorKey.self) { anchor in
            GeometryReader { proxy in
                if showFilmPopover {
                    FilmPopoverOverlay(
                        selectedPreset: selectedPresetBinding,
                        grainEnabled: $grainEnabled,
                        halationEnabled: $halationEnabled,
                        currentAspect: framingState.aspect,
                        anchorRect: anchor.map { proxy[$0] },
                        containerSize: proxy.size,
                        onApplyRecipe: { recipe in
                            selectedPresetRaw = recipe.preset.rawValue
                            grainEnabled = recipe.grain
                            halationEnabled = recipe.halation
                            framingState.setAspect(recipe.aspect)
                        },
                        onDismiss: {
                            withAnimation(.easeOut(duration: 0.15)) {
                                showFilmPopover = false
                            }
                        }
                    )
                }
                if showAspectPopover {
                    AspectRatioPopoverOverlay(
                        selectedAspect: framingState.aspect,
                        onSelect: { preset in
                            framingState.setAspect(preset)
                            scanCache.invalidate()
                        },
                        onDismiss: {
                            withAnimation(.easeOut(duration: 0.15)) {
                                showAspectPopover = false
                            }
                        }
                    )
                }
            }
        }
        .sheet(isPresented: $showOptionsPopover) {
            SightlineSettingsSheet(
                themeMode: themeModeBinding,
                showProHUD: $showProHUD,
                showGrid: $showGrid,
                autoShootEnabled: $autoShootEnabled,
                mirrorFrontCamera: $mirrorFrontCamera,
                supportsRAW: cameraManager.supportsRAW,
                preferRAWCapture: $cameraManager.preferRAWCapture,
                hasReferenceImage: referenceImage != nil,
                onClearReference: {
                    referenceImage = nil
                    referenceCutoutImage = nil
                },
                onPickReference: {
                    showReferencePicker = true
                },
                onDismiss: {
                    showOptionsPopover = false
                }
            )
        }
        .overlayPreferenceValue(ViewfinderAnchorKey.self) { vfAnchor in
            GeometryReader { proxy in
                if let flyImg = flyingThumbImage, let vfAnchor {
                    let startRect = proxy[vfAnchor]
                    FlyToGalleryOverlay(
                        image: flyImg,
                        startRect: startRect,
                        isAnimating: isFlyingThumbAnimating
                    )
                }
            }
            .allowsHitTesting(false)
        }
        .overlayPreferenceValue(GalleryThumbAnchorKey.self) { thumbAnchor in
            GeometryReader { proxy in
                if let flyImg = flyingThumbImage, let thumbAnchor {
                    let targetRect = proxy[thumbAnchor]
                    Color.clear
                        .onAppear {
                            NotificationCenter.default.post(
                                name: .sightlineGalleryTargetUpdated,
                                object: NSValue(cgRect: targetRect)
                            )
                        }
                        .onChange(of: flyImg) { _, _ in
                            NotificationCenter.default.post(
                                name: .sightlineGalleryTargetUpdated,
                                object: NSValue(cgRect: targetRect)
                            )
                        }
                }
            }
            .allowsHitTesting(false)
        }
    }

    private var outerBackdrop: some View {
        Group {
            if isGlowActive {
                glowSwatches[glowColorIndex].color.opacity(glowBrightness)
            } else {
                palette.background
            }
        }
    }

    private var viewfinderSection: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                ZStack {
                    MetalPreviewView(
                        cameraManager: cameraManager,
                        lockedRect: nil,
                        preset: selectedPreset,
                        grainEnabled: grainEnabled,
                        halationEnabled: halationEnabled,
                        isPaused: !isViewfinderActive,
                        preferredFPS: cameraManager.isThermallyThrottled ? 30 : 60
                    )
                    .clipped()

                    if referenceImage != nil {
                        ReferenceOverlayView(
                            referenceImage: referenceImage,
                            cutoutImage: referenceCutoutImage,
                            useCutoutOnly: useCutoutOnly,
                            opacity: referenceOpacity,
                            isGuideVisible: isGuideVisible
                        )
                    }

                    if showGrid {
                        GridOverlayView()
                    }

                    if countdownRemaining == nil && (framingState.phase == .idle || framingState.phase.lockedRect != nil) {
                        HorizonLevelContainer(motionTracker: motionTracker)
                    }

                    ScanSweepOverlayView(isScanning: isScanning)

                    FramingOverlayView(
                        framingState: $framingState,
                        lockScreenOffset: effectiveLockOffset,
                        aiBadgeText: activeAIBadgeText,
                        onLock: { rect in
                            beginAimTracking(for: rect)
                        },
                        onAlignedTap: {
                            if case .locked(let rect) = framingState.phase {
                                enterZoomedState(for: rect)
                            }
                        }
                    )
                }
                .contentShape(Rectangle())
                .simultaneousGesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            guard framingState.phase == .idle || framingState.phase.zoomedTarget != nil else { return }
                            let norm = CGPoint(
                                x: min(max(value.location.x / max(geo.size.width, 1), 0.05), 0.95),
                                y: min(max(value.location.y / max(geo.size.height, 1), 0.05), 0.95)
                            )
                            handleTapFocus(at: norm, lock: false)
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            lastTouchNorm = CGPoint(
                                x: min(max(value.location.x / max(geo.size.width, 1), 0.05), 0.95),
                                y: min(max(value.location.y / max(geo.size.height, 1), 0.05), 0.95)
                            )
                        }
                )
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.45)
                        .onEnded { _ in
                            guard framingState.phase == .idle || framingState.phase.zoomedTarget != nil else { return }
                            handleTapFocus(at: lastTouchNorm ?? focusPoint ?? CGPoint(x: 0.5, y: 0.5), lock: true)
                        }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { scale in
                            let base = pinchStartZoom ?? cameraManager.activeDisplayZoom
                            pinchStartZoom = base
                            if framingState.phase.zoomedTarget != nil {
                                framingState.reset()
                                lastLockedRectForReveal = nil
                                preZoomWideSnapshot = nil
                            }
                            cameraManager.rampToDisplayZoom(base * scale, rate: 24.0)
                        }
                        .onEnded { _ in
                            pinchStartZoom = nil
                        }
                )

                ProCameraHUD(
                    focalLengthMM: cameraManager.liveFocalLengthMM,
                    shutterText: cameraManager.liveShutterText,
                    shutterSeconds: cameraManager.liveShutterSeconds,
                    iso: cameraManager.liveISO,
                    exposureBias: cameraManager.liveExposureBias,
                    histogram: cameraManager.lumaHistogram,
                    isAEAFLocked: cameraManager.isAEAFLocked,
                    isManualExposure: cameraManager.isManualExposureActive,
                    minISO: cameraManager.minSupportedISO,
                    maxISO: cameraManager.maxSupportedISO,
                    minShutterSeconds: cameraManager.minSupportedShutterSeconds,
                    maxShutterSeconds: cameraManager.maxSupportedShutterSeconds,
                    showTelemetry: showProHUD,
                    focusPoint: focusPoint,
                    onExposureChanged: { ev in
                        cameraManager.setExposureBias(ev)
                        scheduleFocusDismissIfNeeded()
                    },
                    onManualExposureChanged: { iso, secs in
                        cameraManager.setManualExposure(iso: iso, shutterSeconds: secs)
                    },
                    onUnlockAEAF: {
                        cameraManager.unlockFocusAndExposure()
                        focusPoint = nil
                    }
                )

            VStack {
                if cameraManager.isRecordingVideo {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(Color(red: 0.94, green: 0.22, blue: 0.24))
                            .frame(width: 8, height: 8)
                        Text(formatRecordingDuration(cameraManager.recordingDurationSeconds))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.72), in: Capsule())
                    .padding(.top, showProHUD ? 44 : 12)
                } else if let savedToastText {
                    Text(savedToastText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.72), in: Capsule())
                        .padding(.top, showProHUD ? 44 : 12)
                } else if countdownRemaining != nil || sessionTargetCount > 1 {
                    let isRunning = sessionShotIndex > 0 || countdownRemaining != nil
                    HStack(spacing: 0) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(EditorialPalette.frameYellow)
                                .frame(width: 6, height: 6)
                            Text(sessionTargetCount > 1 ? (isRunning ? "NEXT PHOTO" : "BURST MODE") : "TIMER")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .tracking(1.0)
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 14)
                        .frame(maxHeight: .infinity)
                        .background(maroon)

                        HStack(spacing: 12) {
                            if let sec = countdownRemaining {
                                Text("\(sec)")
                                    .font(.system(size: 25, weight: .semibold, design: .serif))
                                    .italic()
                                    .foregroundStyle(.white)
                                    .monospacedDigit()
                            } else if sessionTargetCount > 1 && sessionShotIndex == 0 {
                                Text("\(sessionTargetCount)×")
                                    .font(.system(size: 22, weight: .semibold, design: .serif))
                                    .italic()
                                    .foregroundStyle(.white)
                                    .monospacedDigit()
                            }

                            Spacer(minLength: 8)

                            if sessionTargetCount > 1 {
                                Text(sessionShotIndex > 0 ? "\(sessionShotIndex) / \(sessionTargetCount)" : "READY")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .monospacedDigit()
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(maxHeight: .infinity)
                        .background(.ultraThinMaterial)
                    }
                    .frame(height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.22), lineWidth: 1)
                    )
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                } else if let coaching = liveCoachingMessage {
                    Text(coaching)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.58), in: Capsule())
                        .padding(.top, 12)
                }
                Spacer()
            }
            .allowsHitTesting(false)

            if let countdownRemaining {
                Text("\(countdownRemaining)")
                    .font(.system(size: 72, weight: .bold, design: .serif))
                    .italic()
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.55), radius: 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }

            if showShutterFlash {
                Color.white
                    .opacity(0.85)
                    .allowsHitTesting(false)
            }

            if cameraManager.authorizationStatus == .denied || cameraManager.authorizationStatus == .restricted {
                CameraPermissionOverlay()
            }

            VStack(spacing: 8) {
                if referenceImage != nil {
                    ReferenceControlsPill(
                        useCutoutOnly: $useCutoutOnly,
                        opacity: $referenceOpacity,
                        isGuideVisible: $isGuideVisible,
                        onClear: {
                            referenceImage = nil
                            referenceCutoutImage = nil
                        }
                    )
                    .padding(.horizontal, 12)
                }

                ZoomPillBar(
                    capabilities: cameraManager.capabilities,
                    activeZoom: cameraManager.activeZoom,
                    activeDisplayZoom: cameraManager.activeDisplayZoom,
                    zoomedTarget: framingState.phase.zoomedTarget,
                    rotationDegrees: cameraManager.interfaceRotationDegrees,
                    palette: palette,
                    onSelectPreset: { preset in
                        resetFramingToWide(zoomTo: preset)
                    },
                    onScrubZoom: { displayZoom in
                        if framingState.phase.zoomedTarget != nil {
                            framingState.reset()
                            lastLockedRectForReveal = nil
                            preZoomWideSnapshot = nil
                        }
                        cameraManager.rampToDisplayZoom(displayZoom, rate: 24.0)
                    }
                )
            }
            .padding(.bottom, 12)
            }
        }
        .aspectRatio(framingState.aspect.ratio, contentMode: .fit)
        .background(Color(white: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: isGlowActive ? 22 : 10, style: .continuous))
        .shadow(color: .black.opacity(themeMode == .cream ? 0.12 : 0.0), radius: 14, y: 6)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: framingState.aspect)
    }

    private var liveCoachingMessage: String? {
        if case .locked(let rect) = framingState.phase {
            if case .tilted(let roll) = motionTracker.horizonState, abs(roll) > 2.5 {
                let deg = Int(abs(roll).rounded())
                return roll > 0 ? "↺ Tilt left \(deg)° to level" : "↻ Tilt right \(deg)° to level"
            }
            let offset = effectiveLockOffset
            let dx = (rect.midX + offset.width) - 0.5
            let dy = (rect.midY + offset.height) - 0.5
            if abs(dx) > abs(dy) && abs(dx) > 0.08 {
                return dx > 0 ? "→ Move frame right" : "← Move frame left"
            } else if abs(dy) > 0.08 {
                return dy > 0 ? "↓ Tilt down slightly" : "↑ Tilt up slightly"
            }
            return "Aligned · Hold steady ✓"
        }
        return nil
    }

    private var activeAIBadgeText: String? {
        guard framingState.phase != .idle,
              framingState.phase.zoomedTarget == nil,
              let cand = scanCache.activeCandidate else {
            return nil
        }
        if cand.confidencePercent > 0 {
            let isTop = scanCache.activeIndex == 0
            return isTop ? "✦ \(cand.label.uppercased()) · BEST MATCH" : "✦ \(cand.label.uppercased())"
        }
        return "✦ SUGGESTED FRAME"
    }

    private var guidanceLine: some View {
        Group {
            if photosDeniedBanner {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Photos permission off · Tap to enable in Settings")
                        .foregroundStyle(Color(red: 0.85, green: 0.22, blue: 0.24))
                }
                .buttonStyle(.plain)
            } else if isScanning {
                Text("Analyzing faces, subjects & light…")
                    .foregroundStyle(palette.accent)
            } else if case .sizing = framingState.phase,
                      let cand = scanCache.activeCandidate,
                      scanCache.candidates.count > 1 {
                HStack(spacing: 8) {
                    Text("\(cand.detailTip) · Tap box to lock")
                        .foregroundStyle(palette.accent)
                        .lineLimit(1)

                    Button {
                        cycleNextScanPick()
                    } label: {
                        Text("Pick \(scanCache.activeIndex + 1)/\(scanCache.candidates.count) ↻")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.onAccentText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(palette.accent, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else if let text = framingState.guidanceText {
                Text(text)
                    .foregroundStyle(framingState.phase == .idle ? palette.secondaryText : palette.accent)
            } else if case .zoomed = framingState.phase {
                Text("Zoomed · Shoot or tap ↺ to reset")
                    .foregroundStyle(palette.secondaryText)
            } else if let cand = scanCache.activeCandidate {
                Text("\(cand.detailTip) · Align + inside box")
                    .foregroundStyle(palette.accent)
            } else {
                Text("Line up + with the yellow box")
                    .foregroundStyle(palette.accent)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .lineLimit(1)
    }

    private func applyOnboardingProfile(_ style: SightlineSetupStyle) {
        // Always start the live camera clean with no automatic filter applied.
        selectedPresetRaw = FilmPreset.clean.rawValue
        grainEnabled = false
        halationEnabled = false

        switch style {
        case .quick:
            showProHUD = false
            timerSeconds = 0
            sessionTargetCount = 1
        case .creator:
            showProHUD = false
            timerSeconds = 3
            sessionTargetCount = 3
        case .editorial:
            showProHUD = true
            timerSeconds = 0
            sessionTargetCount = 1
        case .raw:
            showProHUD = true
            timerSeconds = 0
            sessionTargetCount = 1
            if cameraManager.supportsRAW {
                cameraManager.preferRAWCapture = true
            }
        }
    }

    private func loadReferencePhoto(from item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let uiImage: UIImage? = await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1600
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else {
                return nil
            }
            return UIImage(cgImage: cg)
        }.value
        guard let uiImage else { return }
        referencePickerItem = nil
        applySelectedReferenceImage(uiImage)
    }

    private func applySelectedReferenceImage(_ uiImage: UIImage) {
        referenceImage = uiImage
        referenceCutoutImage = nil
        useCutoutOnly = false
        isGuideVisible = true
        referenceCutoutTask?.cancel()
        referenceCutoutTask = Task {
            let cutout = await ReferenceCutoutHelper.extractSubjectCutout(from: uiImage)
            guard !Task.isCancelled, referenceImage != nil else { return }
            referenceCutoutImage = cutout
        }
    }

    private func handleTapFocus(at normalizedPoint: CGPoint, lock: Bool) {
        let haptic = UIImpactFeedbackGenerator(style: .light)
        haptic.impactOccurred()
        focusPoint = normalizedPoint
        cameraManager.focusAndExpose(at: normalizedPoint, lock: lock)
        scheduleFocusDismissIfNeeded()
    }

    private func scheduleFocusDismissIfNeeded() {
        focusDismissTask?.cancel()
        guard !cameraManager.isAEAFLocked else { return }
        focusDismissTask = Task {
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled, !cameraManager.isAEAFLocked else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                focusPoint = nil
            }
        }
    }

    private func resetFramingToWide(zoomTo preset: ZoomPreset) {
        autoShootTask?.cancel()
        autoShootTask = nil
        framingState.reset()
        motionTracker.clearLockAnchor()
        cameraManager.stopSubjectTracking()
        lastLockedRectForReveal = nil
        preZoomWideSnapshot = nil
        scanCache.invalidate()
        cameraManager.setZoom(preset)
    }

    private func beginAimTracking(for rect: CGRect) {
        lockBaseZoom = cameraManager.activeDisplayZoom
        motionTracker.markLockAnchor(baseDisplayZoom: lockBaseZoom)
        cameraManager.startSubjectTracking(normalizedUIRect: rect)

        let tolerance = max(0.065, rect.width * 0.28)
        if hypot(rect.midX - 0.5, rect.midY - 0.5) <= tolerance {
            Task {
                try? await Task.sleep(for: .milliseconds(280))
                guard case .locked(let currentRect) = framingState.phase, currentRect == rect else { return }
                enterZoomedState(for: rect)
            }
        }
    }

    private func enterZoomedState(for rect: CGRect) {
        let targetZoom = ZoomMath.targetDisplayZoom(
            forNormalizedBoxWidth: rect.width,
            baseDisplayZoom: lockBaseZoom,
            capabilities: cameraManager.capabilities,
            maxDisplayZoom: 2.0
        )
        lastLockedRectForReveal = rect
        Task { @MainActor in
            if let wideCG = await cameraManager.captureSnapshotForScanAsync() {
                preZoomWideSnapshot = UIImage(cgImage: wideCG)
            }
        }
        let haptic = UIImpactFeedbackGenerator(style: .light)
        haptic.impactOccurred()
        motionTracker.clearLockAnchor()
        cameraManager.stopSubjectTracking()
        withAnimation(.easeOut(duration: 0.22)) {
            framingState.enterZoomed(targetZoom: targetZoom)
        }
        cameraManager.rampToDisplayZoom(targetZoom, rate: 10.0)

        if autoShootEnabled {
            autoShootTask?.cancel()
            autoShootTask = Task {
                try? await Task.sleep(for: .milliseconds(650))
                guard !Task.isCancelled, framingState.phase.zoomedTarget != nil, isViewfinderActive else { return }
                await handleShutterTap()
            }
        }
    }

    private func handleScanTap() async {
        guard !isScanning else { return }

        if framingState.phase.zoomedTarget != nil {
            framingState.reset()
            cameraManager.stopSubjectTracking()
            lastLockedRectForReveal = nil
            preZoomWideSnapshot = nil
            scanCache.invalidate()
        }

        if ScanCache.shouldInvalidate(angularDeltaDegrees: motionTracker.angularDeltaDegrees()) {
            scanCache.invalidate()
        }

        let scanAspect = framingState.aspect
        if scanCache.isEmpty {
            isScanning = true
            defer { isScanning = false }
            guard let snapshot = await cameraManager.captureSnapshotForScanAsync() else { return }
            do {
                let candidates = try await scanner.scan(
                    cgImage: snapshot,
                    aspect: scanAspect,
                    containerAspect: 3.0 / 4.0,
                    maxCount: 3
                )
                guard framingState.aspect == scanAspect else { return }
                scanCache.store(candidates)
                motionTracker.markScanAnchor()
            } catch {
                alertMessage = error.localizedDescription
                return
            }
        }

        guard framingState.aspect == scanAspect else { return }
        cycleNextScanPick()
    }

    private func cycleNextScanPick() {
        if let nextCandidate = scanCache.nextCandidateInfo() {
            let haptic = UIImpactFeedbackGenerator(style: .medium)
            haptic.impactOccurred()
            framingState.stageScanCandidate(nextCandidate.rect)
        }
    }

    private func handleShutterTap() async {
        guard cameraManager.isReady, !isCapturing, !cameraManager.isRecordingVideo else { return }
        guard CameraManager.hasSufficientStorage() else {
            alertMessage = "Low iPhone storage (< 200 MB). Free up space to save photos."
            return
        }
        if showFilmPopover {
            showFilmPopover = false
        }
        isCapturing = true
        let task = Task { @MainActor in
            defer {
                isCapturing = false
                sessionShotIndex = 0
                countdownRemaining = nil
            }

            let totalShots = max(1, sessionTargetCount)
            for idx in 1...totalShots {
                guard !Task.isCancelled else { break }
                sessionShotIndex = idx
                if timerSeconds > 0 {
                    for sec in stride(from: timerSeconds, through: 1, by: -1) {
                        guard !Task.isCancelled else { break }
                        countdownRemaining = sec
                        try? await Task.sleep(for: .seconds(1))
                    }
                    countdownRemaining = nil
                }
                guard !Task.isCancelled, isViewfinderActive else { break }

                withAnimation(.easeOut(duration: 0.08)) {
                    showShutterFlash = true
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                flashTask?.cancel()
                flashTask = Task {
                    try? await Task.sleep(for: .milliseconds(160))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.12)) {
                        showShutterFlash = false
                    }
                }

                do {
                    let captured = try await cameraManager.capturePhoto(
                        lockedRect: nil,
                        aspect: framingState.aspect,
                        preset: selectedPreset,
                        grain: grainEnabled,
                        halation: halationEnabled
                    )
                    guard !Task.isCancelled else { break }
                    let result: CapturedPhotoResult
                    if framingState.phase.zoomedTarget != nil,
                       let revealRect = lastLockedRectForReveal,
                       let wideImg = preZoomWideSnapshot {
                        result = CapturedPhotoResult(
                            wideImage: wideImg,
                            finalImage: captured.finalImage,
                            ungradedCroppedImage: captured.ungradedCroppedImage,
                            rawOriginalData: captured.rawOriginalData,
                            deferredProxyData: captured.deferredProxyData,
                            metadata: captured.metadata,
                            lockedRect: revealRect,
                            preset: captured.preset,
                            grain: captured.grain,
                            halation: captured.halation
                        )
                    } else {
                        result = captured
                    }

                    let savedID: String?
                    if let proxyData = result.deferredProxyData {
                        do {
                            savedID = try await PhotoLibrarySaver.saveDeferredPhotoProxyData(proxyData)
                        } catch PhotoLibrarySaveError.permissionDenied {
                            throw PhotoLibrarySaveError.permissionDenied
                        } catch {
                            savedID = try await PhotoLibrarySaver.save(result.finalImage, metadata: result.metadata)
                        }
                    } else if let rawData = result.rawOriginalData {
                        savedID = try await PhotoLibrarySaver.saveRawPhotoData(rawData)
                    } else {
                        savedID = try await PhotoLibrarySaver.save(result.finalImage, metadata: result.metadata)
                    }

                    lastVideoThumb = nil
                    latestCaptureAssetID = savedID
                    lastCapture = result.withSavedAssetIdentifier(savedID)
                    lastCaptureThumb = await result.finalImage.byPreparingThumbnail(ofSize: CGSize(width: 160, height: 160))
                    if framingState.phase.zoomedTarget == nil {
                        preZoomWideSnapshot = nil
                    }
                    sessionShotCountBadge += 1
                    triggerFlyToGallery(image: lastCaptureThumb ?? result.finalImage)
                    Task { await refreshLatestLibraryThumbnail() }
                } catch {
                    alertMessage = error.localizedDescription
                    break
                }

                if idx < totalShots {
                    try? await Task.sleep(for: .milliseconds(900))
                }
            }
        }
        captureTask = task
        await task.value
    }

    private func formatRecordingDuration(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func startHoldVideoRecording() async {
        guard cameraManager.isReady, !cameraManager.isRecordingVideo else { return }
        guard CameraManager.hasSufficientStorage() else {
            alertMessage = "Low iPhone storage (< 200 MB). Free up space to record video."
            return
        }
        _ = await cameraManager.requestMicrophoneAccessAsync()
        guard cameraManager.isReady, !cameraManager.isRecordingVideo, isViewfinderActive else { return }
        let haptic = UIImpactFeedbackGenerator(style: .rigid)
        haptic.impactOccurred()
        cameraManager.startVideoRecording(
            aspect: framingState.aspect,
            preset: selectedPreset,
            grain: grainEnabled,
            halation: halationEnabled
        )
    }

    private func refreshPhotosPermissionState() {
        let rwStatus = PhotoLibrarySaver.currentLibraryStatus()
        let addStatus = PhotoLibrarySaver.currentAddOnlyStatus()
        let writeDenied = (addStatus == .denied || addStatus == .restricted) && (rwStatus != .authorized && rwStatus != .limited)
        photosDeniedBanner = writeDenied
        isLimitedPhotosAccess = (rwStatus == .limited)
    }

    private func refreshLatestLibraryThumbnail() async {
        let fetched = await PhotoLibrarySaver.fetchLatestThumbnail(pixelSize: 160)
        latestLibraryThumb = fetched.image
        latestLibraryIsVideo = fetched.isVideo
    }

    private func ensureStartupPermissions() async {
        guard !didRunStartupPermissions, cameraManager.authorizationStatus == .authorized else { return }
        didRunStartupPermissions = true
        let rwStatus = await PhotoLibrarySaver.requestLibraryAccessIfNeeded()
        let addStatus = PhotoLibrarySaver.currentAddOnlyStatus()
        isLimitedPhotosAccess = (rwStatus == .limited)
        photosDeniedBanner = (addStatus == .denied || addStatus == .restricted)
            && (rwStatus != .authorized && rwStatus != .limited)
        if rwStatus != .authorized && !didPromptFullPhotosAccess {
            showPhotosPermissionPrompt = true
            didPromptFullPhotosAccess = true
        }
        await refreshLatestLibraryThumbnail()
    }

    private func showTransientToast(_ text: String) {
        savedToastText = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.0))
            guard !Task.isCancelled else { return }
            if savedToastText == text {
                savedToastText = nil
            }
        }
    }

    private func triggerFlyToGallery(image: UIImage) {
        if UIAccessibility.isReduceMotionEnabled {
            return
        }
        isFlyingThumbAnimating = false
        flyingThumbImage = image
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(.spring(response: 0.62, dampingFraction: 0.86)) {
                isFlyingThumbAnimating = true
            }
            try? await Task.sleep(for: .milliseconds(650))
            flyingThumbImage = nil
            isFlyingThumbAnimating = false
        }
    }

    private func finishHoldVideoRecording() async {
        let haptic = UIImpactFeedbackGenerator(style: .soft)
        haptic.impactOccurred(intensity: 0.85)
        let result = await cameraManager.stopVideoRecording()
        if let thumb = result.thumbnail {
            lastVideoThumb = thumb
        }
        guard let url = result.url else {
            if let err = result.error {
                alertMessage = "Video failed: \(err)"
            }
            cameraManager.requestMicrophoneAccessIfNeeded()
            return
        }
        do {
            try await PhotoLibrarySaver.saveVideo(at: url)
            try? FileManager.default.removeItem(at: url)
            showTransientToast("Video saved ✓")
            Task { await refreshLatestLibraryThumbnail() }
        } catch {
            print("[Sightline] Video save error: \(error.localizedDescription)")
            let outcome = PendingClipStorage.preserveClip(at: url)
            alertMessage = outcome.userFacingMessage(saveError: error.localizedDescription)
        }
        cameraManager.requestMicrophoneAccessIfNeeded()
    }
}

private struct HorizonLevelContainer: View {
    let motionTracker: MotionTracker

    var body: some View {
        HorizonLevelView(state: motionTracker.horizonState)
    }
}

private extension Notification.Name {
    static let sightlineGalleryTargetUpdated = Notification.Name("sightlineGalleryTargetUpdated")
}

private struct FlyToGalleryOverlay: View {
    let image: UIImage
    let startRect: CGRect
    let isAnimating: Bool

    @State private var targetRect: CGRect?

    var body: some View {
        let endRect = targetRect ?? CGRect(x: 26, y: startRect.maxY + 115, width: 46, height: 46)
        let currentRect = isAnimating ? endRect : startRect

        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: max(1, currentRect.width), height: max(1, currentRect.height))
            .clipShape(RoundedRectangle(cornerRadius: isAnimating ? 10 : 24, style: .continuous))
            .shadow(color: .black.opacity(isAnimating ? 0.25 : 0.45), radius: isAnimating ? 6 : 16, y: 4)
            .opacity(isAnimating ? 0.28 : 0.96)
            .position(x: currentRect.midX, y: currentRect.midY)
            .onReceive(NotificationCenter.default.publisher(for: .sightlineGalleryTargetUpdated)) { note in
                if let val = note.object as? NSValue {
                    targetRect = val.cgRectValue
                }
            }
    }
}
