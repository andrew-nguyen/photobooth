import Foundation
import Observation

/// Which top-level screen the app shows.
enum AppRoute: Equatable {
    /// First launch: create the admin PIN (enter twice), then straight to Setup.
    case createPIN
    /// Secure storage could not be read: a plain message with Retry. Never Create PIN (fail closed).
    case pinUnavailable
    /// The PIN record exists but is unreadable: explain, and offer "Reset Photobooth".
    case pinUnreadable
    /// PIN set but no session running: the PIN pad stands in front of Setup.
    case unlock
    /// The Setup screen; `editing` is the running session when the admin re-entered mid-event.
    case setup(editing: SessionConfig?)
    /// Guests are using the booth.
    case guest(SessionConfig)

    /// The pure routing rule. A running event keeps serving guests even when the PIN can't be
    /// checked; only the admin side needs the PIN, and it never falls back to Create PIN.
    static func resolve(pin: PINState, current: SessionConfig?, isAdminUnlocked: Bool) -> AppRoute {
        switch pin {
        case .absent:
            return .createPIN
        case .unavailable, .unreadable:
            if let session = current, !isAdminUnlocked { return .guest(session) }
            return pin == .unavailable ? .pinUnavailable : .pinUnreadable
        case .present:
            switch (current, isAdminUnlocked) {
            case (nil, false): return .unlock
            case (nil, true): return .setup(editing: nil)
            case (let session?, true): return .setup(editing: session)
            case (let session?, false): return .guest(session)
            }
        }
    }
}

/// The app's routing state: first-run PIN → Setup → guest flow, plus the admin gate over the
/// guest flow and the admin idle re-lock. Reads the PIN and session stores (both observable) so
/// the route follows them.
@MainActor
@Observable
final class AppRouter {
    /// Whether the admin has unlocked settings (cleared when guests take over).
    private(set) var isAdminUnlocked = false
    /// Whether the PIN pad is showing over the guest flow.
    private(set) var isGatePresented = false
    /// Changes each time Setup is entered afresh; use as the Setup view's identity so the form
    /// is rebuilt per visit but survives the session being saved underneath it.
    private(set) var setupVisit = UUID()

    /// Attempts and lockout persist across openings of the PIN pad and across launches.
    let gate: AdminGateModel

    /// The guest flow for the current session. Not observed: every change to it coincides with an
    /// observed route change, and `guestModel(for:)` may create it lazily while a view is rendering.
    @ObservationIgnored private var cachedGuestModel: GuestFlowModel?
    @ObservationIgnored private(set) var lastInteraction: Date
    @ObservationIgnored private let pinStore: any PINStore
    @ObservationIgnored private let sessionStore: any SessionStore
    @ObservationIgnored private let makeGuestModel: (SessionConfig) -> GuestFlowModel
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: @MainActor (Duration) async throws -> Void

    init(
        pinStore: any PINStore,
        sessionStore: any SessionStore,
        makeGuestModel: @escaping (SessionConfig) -> GuestFlowModel,
        lockoutStore: GateLockoutStore = InMemoryGateLockoutStore(),
        now: @escaping () -> Date = Date.init,
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.pinStore = pinStore
        self.sessionStore = sessionStore
        self.makeGuestModel = makeGuestModel
        self.now = now
        self.sleep = sleep
        self.lastInteraction = now()
        self.gate = AdminGateModel(verify: { [pinStore] in try pinStore.verify($0) }, now: now, store: lockoutStore)
        if let session = sessionStore.current {
            cachedGuestModel = makeGuestModel(session)
        }
    }

    convenience init(services: AppServices) {
        self.init(pinStore: services.pinStore, sessionStore: services.sessionStore,
                  makeGuestModel: { [services] in services.makeGuestFlowModel(session: $0) },
                  lockoutStore: services.gateLockoutStore)
    }

    var route: AppRoute {
        AppRoute.resolve(pin: pinStore.state, current: sessionStore.current, isAdminUnlocked: isAdminUnlocked)
    }

    var pinState: PINState { pinStore.state }

    /// Keep the screen awake whenever a session is running (guests or admin editing it).
    var keepsScreenAwake: Bool { sessionStore.current != nil }

    /// The guest flow, if one exists.
    var guestModel: GuestFlowModel? { cachedGuestModel }

    /// The guest flow for `session`, created on first use so the guest route can never render blank.
    func guestModel(for session: SessionConfig) -> GuestFlowModel {
        if let cachedGuestModel { return cachedGuestModel }
        let model = makeGuestModel(session)
        cachedGuestModel = model
        return model
    }

    /// The first-launch Create PIN model. It reports success synchronously, in the same update that
    /// makes the PIN present, so the route goes straight to Setup and never flashes the PIN pad.
    func makeCreatePINModel() -> PINSetupModel {
        PINSetupModel(purpose: .create, pinStore: pinStore, onSaved: { [weak self] in self?.pinCreated() })
    }

    // MARK: Events

    /// First-run PIN was saved: the admin just proved they know it, so go straight to Setup.
    func pinCreated() {
        setupVisit = UUID()
        isAdminUnlocked = true
        registerInteraction()
    }

    /// The hot zone was held: show the PIN pad over the guest flow. Any turn in progress is reset
    /// first, so a countdown can't keep shooting (and saving) behind the PIN pad.
    func presentGate() {
        guard case .guest = route else { return }
        cachedGuestModel?.reset()
        isGatePresented = true
        registerInteraction()
    }

    /// Cancel on the PIN pad (or it sat idle): back to the guest screen.
    func dismissGate() {
        isGatePresented = false
        gate.clearEntry()
    }

    /// The correct PIN was entered.
    func unlocked() {
        cachedGuestModel?.reset()   // Already reset when the gate opened; harmless, and covers any other path in.
        isGatePresented = false
        setupVisit = UUID()
        isAdminUnlocked = true
        registerInteraction()
    }

    /// Setup saved `session` as current: hand the booth to guests.
    func sessionStarted(_ session: SessionConfig) {
        if let cachedGuestModel {
            cachedGuestModel.updateSession(session)
        } else {
            cachedGuestModel = makeGuestModel(session)
        }
        isAdminUnlocked = false
        isGatePresented = false
    }

    /// The admin left Setup without changes while a session runs.
    func returnToGuests() {
        guard sessionStore.current != nil else { return }
        isAdminUnlocked = false
    }

    /// The running session was ended from Setup; stay in Setup for a new one.
    func sessionEnded() {
        cachedGuestModel?.reset()
        cachedGuestModel = nil
        setupVisit = UUID()
        isAdminUnlocked = true
    }

    /// "Retry" on the secure-storage screen.
    func retrySecureStorage() {
        pinStore.refresh()
    }

    /// "Reset Photobooth" from the unreadable-PIN screen: erases the current session and recents,
    /// then the PIN record, and returns to Create PIN. Sessions go first so a failure leaves the PIN
    /// record (and therefore this screen) in place to try again.
    func resetPhotobooth() throws {
        guard pinStore.state == .unreadable else { return }
        try sessionStore.eraseAll()
        try pinStore.erase()
        cachedGuestModel?.reset()
        cachedGuestModel = nil
        isGatePresented = false
        isAdminUnlocked = false
        AppLog.app.notice("Photobooth reset after an unreadable PIN record")
    }

    // MARK: Idle re-lock

    /// Any touch or keystroke anywhere in the app.
    func registerInteraction() {
        lastInteraction = now()
        cachedGuestModel?.registerInteraction()
    }

    /// Closes an idle PIN pad over the guest flow, and returns an idle Setup (opened over a running
    /// session) to the guests without saving. Returns whether it did either.
    @discardableResult
    func checkAdminIdle() -> Bool {
        let idle = now().timeIntervalSince(lastInteraction)
        if isGatePresented, idle >= Constants.Admin.gateIdleTimeout {
            AppLog.app.info("PIN pad idle; returning to guests")
            dismissGate()
            return true
        }
        if case .setup(editing: .some) = route, idle >= Constants.Admin.setupIdleTimeout {
            AppLog.app.info("Setup idle during a session; returning to guests without saving")
            returnToGuests()
            return true
        }
        return false
    }

    /// Runs `checkAdminIdle()` every second until the calling task is cancelled (tie it to a view's `.task`).
    func monitorAdminIdle() async {
        while !Task.isCancelled {
            do { try await sleep(Constants.Admin.idleCheckInterval) } catch { return }
            checkAdminIdle()
        }
    }
}
