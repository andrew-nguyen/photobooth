import SwiftUI

/// The app router view: first-run PIN → Setup (behind the PIN pad) → guest flow, with the
/// invisible admin hot zone over the guest flow. Routing decisions live in `AppRouter`.
struct RootView: View {
    let router: AppRouter

    @Environment(AppServices.self) private var services

    var body: some View {
        // Single owner of the idle-timer flag. Setup and the guest flow each hold a `CameraLease`
        // taken on appear and released on disappear, so the shared camera stops only when neither
        // is on screen, in either order.
        content
            .observesInteraction { router.registerInteraction() }
            .onChange(of: router.keepsScreenAwake, initial: true) { _, awake in
                UIApplication.shared.isIdleTimerDisabled = awake
            }
            .task { await router.monitorAdminIdle() }
    }

    @ViewBuilder private var content: some View {
        switch router.route {
        case .createPIN:
            // The model reports success to the router synchronously, so the route moves straight to
            // Setup; `onFinished` has nothing left to do.
            PINSetupView(model: router.makeCreatePINModel(), onFinished: {})
        case .pinUnavailable:
            SecureStorageUnavailableView(onRetry: { router.retrySecureStorage() })
        case .pinUnreadable:
            PINUnreadableView(onReset: { try router.resetPhotobooth() })
        case .unlock:
            AdminGateView(model: router.gate, onUnlock: { router.unlocked() })
        case .setup(let editing):
            setup(editing: editing)
        case .guest(let session):
            guest(session)
        }
    }

    private func setup(editing: SessionConfig?) -> some View {
        let backToGuests: (() -> Void)? = editing == nil ? nil : { router.returnToGuests() }
        // Built per render but kept by `SetupView`'s `@State` once per visit (`setupVisit`); both inits are side-effect free.
        return SetupView(
            model: SetupModel(dependencies: .live(services), editing: editing),
            camera: SetupCamera(services: services),
            onSessionStarted: { router.sessionStarted($0) },
            onBackToGuests: backToGuests,
            onSessionEnded: { router.sessionEnded() })
        .id(router.setupVisit)
    }

    /// Never blank: the guest model is created on demand for the running session.
    private func guest(_ session: SessionConfig) -> some View {
        let model = router.guestModel(for: session)
        return ZStack {
            GuestFlowView(model: model)
                .adminHotZone(onPress: { model.registerInteraction() }, onTrigger: { router.presentGate() })
            if router.isGatePresented {
                gate
                    .transition(.opacity)
            }
        }
        .animation(AdminStyle.Motion.gate, value: router.isGatePresented)
    }

    /// What the hot zone opens: the PIN pad, or a plain recovery screen when the PIN can't be checked.
    @ViewBuilder private var gate: some View {
        switch router.pinState {
        case .unavailable:
            SecureStorageUnavailableView(onRetry: { router.retrySecureStorage() }, onCancel: { router.dismissGate() })
        case .unreadable:
            PINUnreadableView(onReset: { try router.resetPhotobooth() }, onCancel: { router.dismissGate() })
        case .present, .absent:
            AdminGateView(model: router.gate, onUnlock: { router.unlocked() }, onCancel: { router.dismissGate() })
        }
    }
}

#Preview("First launch") {
    let services = AppServices.fakes()
    RootView(router: AppRouter(services: services)).environment(services)
}
