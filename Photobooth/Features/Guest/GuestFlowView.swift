import SwiftUI

/// The guest-facing kiosk: one entry point that hosts every guest screen for `model.state`.
///
/// Embed it full screen and provide `AppServices` in the environment. While on screen it runs
/// the capture pipeline (through a `CameraLease`), a `CameraHealthMonitor` that retries a failed or
/// stalled camera, and the idle-reset monitor (the app router keeps the iPad awake). It leaves the
/// top-left `Constants.Admin.hotZoneSize` corner free of controls for the admin gate.
///
/// Touches are counted as activity by the app-wide `InteractionObserver` (installed by `RootView`),
/// not by a gesture on this view, so no gesture here can compete with a button for a tap.
struct GuestFlowView: View {
    @Bindable var model: GuestFlowModel

    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// This screen's claim on the shared camera: taken on appear, given back on disappear.
    @State private var cameraLease: CameraLease?
    @State private var camera: CameraHealthMonitor?

    private var screen: GuestScreen { GuestScreen(model.state) }

    var body: some View {
        ZStack {
            background
            ZStack { content }
                .id(screen)
                .transition(transition(for: screen))
            bannerLayer
        }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...GuestStyle.TypeScale.maxDynamicType)
        .animation(GuestStyle.Motion.screenChange, value: screen)
        .animation(GuestStyle.Motion.screenChange, value: model.proposedStripID)
        .onChange(of: model.contactInput) { model.registerInteraction() }
        .onChange(of: camera?.health) { _, health in model.setCameraReady(health?.problemMessage == nil) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, let camera { Task { await camera.attemptStart() } }
        }
        .onAppear(perform: claimCamera)
        .task { await startServices() }
        .onDisappear(perform: stopServices)
        .sheet(item: composeRequest) { request in
            ComposeSheet(request: request) { model.composeFinished($0) }
        }
        .alert(GuestCopy.errorTitle, isPresented: presence(of: model.errorMessage, dismiss: model.dismissError)) {
            Button(GuestCopy.okButton) { model.dismissError() }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert(GuestCopy.alertTitle, isPresented: presence(of: model.alertMessage, dismiss: model.dismissAlert)) {
            Button(GuestCopy.okButton) { model.dismissAlert() }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }

    // MARK: Layers

    @ViewBuilder private var background: some View {
        if screen.showsLivePreview {
            LivePreviewView(provider: services.pipeline, compositor: services.compositor)
                .ignoresSafeArea()
                .overlay { GuestPreviewVignette() }
                .accessibilityLabel(GuestCopy.livePreview)
                .transition(.opacity)
        } else {
            GuestBackground()
                .transition(.opacity)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .attract:
            GuestAttractView(
                eventName: model.session.eventNameSingleLine, font: model.session.captionFont, photoCount: model.session.photoCount,
                cameraProblem: camera?.health.problemMessage, isStartEnabled: model.isCameraReady,
                onStart: { model.start() })
        case let .countdown(shot, total, secondsRemaining):
            GuestCountdownView(shot: shot, total: total, secondsRemaining: secondsRemaining, onCancel: { model.cancelShoot() })
        case let .captured(shot, total, photo):
            GuestCapturedView(photo: photo, shot: shot, total: total)
        case .composing:
            GuestComposingView()
        case .review(let set):
            GuestReviewView(
                strip: set.strip, canRetake: model.canRetake,
                onSend: { model.chooseSend() }, onRetake: { model.retake() })
        case .choosing(let choices):
            if let proposed = choices.options.first(where: { $0.backdropID == model.proposedStripID }) {
                GuestStripConfirmView(
                    strip: proposed.preview,
                    onConfirm: { model.confirmProposedStrip() }, onBack: { model.cancelProposedStrip() })
                    .transition(.opacity)
            } else {
                GuestStripCarouselView(
                    options: choices.options, canRetake: model.canRetake,
                    onPick: { model.proposeStrip(backdropID: $0.backdropID) }, onRetake: { model.retake() })
                    .transition(.opacity)
            }
        case .send:
            GuestSendView(
                kind: model.contactKind, contact: $model.contactInput, isContactValid: model.isContactValid,
                onSelectKind: { model.selectContactKind($0) }, onPhoneKey: { model.pressPhoneKey($0) },
                onSubmit: { model.submitContact() }, onSkip: { model.skip() })
        case .done:
            GuestDoneView()
        }
    }

    private var bannerLayer: some View {
        VStack {
            if let message = GuestCopy.saveBanner(for: model.saveStatus) {
                GuestSaveBanner(message: message) { model.dismissSaveBanner() }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer()
        }
        .padding(.top, GuestStyle.Layout.reservedCorner)
        .padding(.horizontal, GuestStyle.Layout.screenPadding)
        .animation(GuestStyle.Motion.bannerChange, value: model.saveStatus)
    }

    private func transition(for screen: GuestScreen) -> AnyTransition {
        if case .captured = screen {
            // The flash must hit instantly; the frozen photo then fades back to the preview.
            return .asymmetric(insertion: .identity, removal: .opacity)
        }
        guard !reduceMotion else { return .opacity }
        switch screen {
        case .review, .choosing, .send, .done:
            return .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity)
        default:
            return .opacity
        }
    }

    // MARK: Bindings

    private var composeRequest: Binding<ComposeRequest?> {
        Binding(
            get: { model.composeRequest },
            set: { newValue in
                // Swiping the sheet away counts as cancelling.
                if newValue == nil, model.composeRequest != nil { model.composeFinished(.cancelled) }
            })
    }

    private func presence(of message: String?, dismiss: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { dismiss() } })
    }

    // MARK: Lifecycle

    /// Synchronous, so the claim is counted before the screen that was showing can release its own.
    private func claimCamera() {
        if cameraLease == nil { cameraLease = services.pipeline.acquireCamera() }
    }

    /// Runs for as long as the view is on screen (the `.task` is cancelled on disappear).
    private func startServices() async {
        guard !Task.isCancelled else { return }   // Already gone: start nothing that would outlive it.
        model.startIdleMonitoring()
        claimCamera()
        guard let lease = cameraLease else { return }
        let pipeline = services.pipeline
        let monitor = CameraHealthMonitor(start: { try await lease.start() }, frameAge: { pipeline.latestFrameAge() })
        camera = monitor
        await monitor.run()
    }

    private func stopServices() {
        model.stopIdleMonitoring()
        cameraLease?.release()
        cameraLease = nil
        camera = nil
    }
}

/// Darkens only the top and bottom edges of the live preview, so panels and buttons there
/// stand out while the guests' faces in the middle stay true to the photo.
private struct GuestPreviewVignette: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: GuestStyle.Palette.previewScrim, location: 0),
                .init(color: .clear, location: GuestStyle.Effects.vignetteEdge),
                .init(color: .clear, location: 1 - GuestStyle.Effects.vignetteEdge),
                .init(color: GuestStyle.Palette.previewScrim, location: 1),
            ],
            startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Previews

@MainActor
private func previewModel(services: AppServices, photoCount: Int = Constants.Session.defaultPhotoCount) -> GuestFlowModel {
    let session = SessionConfig(
        eventName: "Maya's 30th Birthday", albumName: "Maya's 30th", photoCount: photoCount,
        countdownSeconds: Constants.Session.defaultCountdownSeconds, backdropID: Constants.Backdrops.fallbackID)
    return services.makeGuestFlowModel(session: session)
}

#Preview("Guest flow (live)", traits: .portrait) {
    let services = AppServices.fakes()
    return GuestFlowView(model: previewModel(services: services))
        .environment(services)
}

#Preview("Guest flow, save fails, email only", traits: .portrait) {
    let services = AppServices.fakes(
        photoSaver: FakePhotoLibrarySaver(failure: .accessDenied(.denied)),
        composeAvailability: FakeComposeAvailability(canSendText: false))
    return GuestFlowView(model: previewModel(services: services, photoCount: 1))
        .environment(services)
}
