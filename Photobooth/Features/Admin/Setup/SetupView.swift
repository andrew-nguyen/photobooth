import SwiftUI

/// The single portrait Setup screen: previews band on top, the form below (scrolling),
/// and Start Session pinned at the bottom (above the keyboard when it is up).
struct SetupView: View {
    @State private var model: SetupModel
    @State private var camera: SetupCamera
    let onSessionStarted: (SessionConfig) -> Void
    let onBackToGuests: (() -> Void)?
    let onSessionEnded: () -> Void

    @Environment(AppServices.self) private var services
    @Environment(\.openURL) private var openURL
    @FocusState private var focus: SetupField?
    @State private var reminderSession: SessionConfig?
    @State private var isChangingPIN = false
    @State private var isConfirmingEnd = false
    @State private var scrollTarget: SetupField?
    @State private var dismissedIssues: Set<String> = []

    init(model: SetupModel, camera: SetupCamera, onSessionStarted: @escaping (SessionConfig) -> Void,
         onBackToGuests: (() -> Void)?, onSessionEnded: @escaping () -> Void) {
        _model = State(initialValue: model)
        _camera = State(initialValue: camera)
        self.onSessionStarted = onSessionStarted
        self.onBackToGuests = onBackToGuests
        self.onSessionEnded = onSessionEnded
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                SetupHeader(model: model, onBackToGuests: onBackToGuests,
                            onChangePIN: { isChangingPIN = true }, onEndSession: { isConfirmingEnd = true })
                PreviewBand(model: model, camera: camera, onAllowCamera: allowCamera)
                    .frame(height: bandHeight(for: proxy.size.height))
                form
                StartSessionBar(isEditing: model.isEditingRunningSession, isWorking: model.isStarting,
                                errorCount: model.visibleErrorCount, action: { Task { await start() } })
            }
        }
        .background(Color(.systemBackground))
        .onAppear { camera.appeared() }
        .task { await camera.refresh() }
        .onDisappear { camera.disappeared() }
        .modifier(SetupPresentations(
            model: model, reminderSession: $reminderSession, isChangingPIN: $isChangingPIN,
            isConfirmingEnd: $isConfirmingEnd, onSessionStarted: onSessionStarted,
            onEndConfirmed: endSession, onRetryStart: { ignoring in Task { await start(ignoringPhotos: ignoring) } }))
    }

    private var form: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: Constants.Setup.sectionSpacing) {
                    ForEach(services.startupIssues.filter { !dismissedIssues.contains($0) }, id: \.self) { issue in
                        NoticeBanner(message: issue) { dismissedIssues.insert(issue) }
                    }
                    SetupFormView(model: model, focus: $focus)
                }
                .padding(Constants.Setup.screenPadding)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: focus) { _, field in
                guard let field else { return }
                withAnimation { scroller.scrollTo(field, anchor: .center) }
            }
            .onChange(of: scrollTarget) { _, field in
                guard let field else { return }
                withAnimation { scroller.scrollTo(field, anchor: .top) }
                scrollTarget = nil
            }
        }
    }

    private func bandHeight(for screenHeight: CGFloat) -> CGFloat {
        (screenHeight * Constants.Setup.previewBandHeightFraction).clamped(to: Constants.Setup.previewBandHeightRange)
    }

    // MARK: Actions

    private func start(ignoringPhotos: Bool = false) async {
        focus = nil
        switch await model.start(ignoringPhotosAccess: ignoringPhotos) {
        case .invalid(let field):
            scrollTarget = field
            if field != .backdrop { focus = field }
        case .saved(let session, let isNew):
            if isNew {
                reminderSession = session
            } else {
                onSessionStarted(session)
            }
        case .needsPermissions:
            await camera.refresh()   // The prompt may have just allowed the camera.
        case .failed:
            break
        }
    }

    private func endSession() {
        if model.endSession() { onSessionEnded() }
    }

    /// "Allow Camera" asks; when access was turned off, only Settings can fix it.
    private func allowCamera() {
        guard camera.permission != .denied else {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            return
        }
        Task { await camera.requestAccess() }
    }
}

/// Alerts and sheets for Setup, kept apart so the main view stays readable.
private struct SetupPresentations: ViewModifier {
    @Bindable var model: SetupModel
    @Binding var reminderSession: SessionConfig?
    @Binding var isChangingPIN: Bool
    @Binding var isConfirmingEnd: Bool
    let onSessionStarted: (SessionConfig) -> Void
    let onEndConfirmed: () -> Void
    /// Retries Start; `true` skips the Photos check.
    let onRetryStart: (Bool) -> Void

    @Environment(AppServices.self) private var services

    func body(content: Content) -> some View {
        content
            .alert("Something went wrong", isPresented: errorShown) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
            .confirmationDialog(endTitle, isPresented: $isConfirmingEnd, titleVisibility: .visible) {
                Button("End Session", role: .destructive, action: onEndConfirmed)
            } message: {
                Text("Guests won’t be able to use the booth until you start a new session. Photos already taken stay in the album.")
            }
            .sheet(isPresented: permissionsShown) {
                PermissionProblemsView(
                    problems: model.permissionProblems,
                    onCheckAgain: { model.dismissPermissionProblems(); onRetryStart(false) },
                    onStartWithoutSaving: photosOnly ? { model.dismissPermissionProblems(); onRetryStart(true) } : nil,
                    onClose: model.dismissPermissionProblems)
            }
            .sheet(item: $reminderSession) { session in
                GuidedAccessReminderView {
                    reminderSession = nil
                    onSessionStarted(session)
                }
            }
            .sheet(isPresented: $isChangingPIN) {
                PINSetupView(model: PINSetupModel(purpose: .change, pinStore: services.pinStore),
                             onFinished: { isChangingPIN = false }, onCancel: { isChangingPIN = false })
            }
    }

    private var endTitle: String {
        "End “\(model.editingSession?.eventName ?? "this session")”?"
    }

    private var photosOnly: Bool {
        model.permissionProblems.allSatisfy { if case .photos = $0 { true } else { false } }
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    private var permissionsShown: Binding<Bool> {
        Binding(get: { !model.permissionProblems.isEmpty }, set: { if !$0 { model.dismissPermissionProblems() } })
    }
}

#Preview("New session", traits: .portrait) {
    let services = AppServices.fakes()
    SetupView(model: SetupModel(dependencies: .live(services)), camera: SetupCamera(services: services),
              onSessionStarted: { _ in }, onBackToGuests: nil, onSessionEnded: {})
        .environment(services)
}

#Preview("Editing a running session", traits: .portrait) {
    let session = SessionConfig(eventName: "Maya’s 30th", albumName: "Maya 30", photoCount: 4,
                                backdropID: "birthday-balloons")
    let services = AppServices.fakes(session: session)
    SetupView(model: SetupModel(dependencies: .live(services), editing: session), camera: SetupCamera(services: services),
              onSessionStarted: { _ in }, onBackToGuests: {}, onSessionEnded: {})
        .environment(services)
}
