import Foundation
import Testing
@testable import Photobooth

@MainActor
struct RouterTests {
    let session = SessionConfig(eventName: "Gala", albumName: "Gala", backdropID: "x")

    private func makeRouter(pin: String? = nil, current: SessionConfig? = nil)
        throws -> (AppRouter, KeychainPINStore, InMemorySessionStore) {
        let pinStore = KeychainPINStore(storage: InMemorySecretStorage())
        if let pin { try pinStore.setPIN(pin) }
        let sessionStore = InMemorySessionStore(current: current, recents: current.map { [$0] } ?? [])
        let services = AppServices.fakes()
        let router = AppRouter(pinStore: pinStore, sessionStore: sessionStore,
                               makeGuestModel: { services.makeGuestFlowModel(session: $0) })
        return (router, pinStore, sessionStore)
    }

    // MARK: Pure rule

    @Test func resolveCoversEveryCase() {
        #expect(AppRoute.resolve(pin: .absent, current: nil, isAdminUnlocked: false) == .createPIN)
        #expect(AppRoute.resolve(pin: .absent, current: session, isAdminUnlocked: true) == .createPIN)
        #expect(AppRoute.resolve(pin: .present, current: nil, isAdminUnlocked: false) == .unlock)
        #expect(AppRoute.resolve(pin: .present, current: nil, isAdminUnlocked: true) == .setup(editing: nil))
        #expect(AppRoute.resolve(pin: .present, current: session, isAdminUnlocked: false) == .guest(session))
        #expect(AppRoute.resolve(pin: .present, current: session, isAdminUnlocked: true) == .setup(editing: session))
    }

    @Test func unreadableOrUnavailablePINNeverOffersCreatePIN() {
        for state in [PINState.unavailable, .unreadable] {
            let screen: AppRoute = state == .unavailable ? .pinUnavailable : .pinUnreadable
            #expect(AppRoute.resolve(pin: state, current: nil, isAdminUnlocked: false) == screen)
            #expect(AppRoute.resolve(pin: state, current: nil, isAdminUnlocked: true) == screen)
            #expect(AppRoute.resolve(pin: state, current: session, isAdminUnlocked: true) == screen)
            // A running event keeps serving guests; only the admin side needs the PIN.
            #expect(AppRoute.resolve(pin: state, current: session, isAdminUnlocked: false) == .guest(session))
        }
    }

    // MARK: Flows

    @Test func firstLaunchCreatesPINThenGoesToSetup() throws {
        let (router, pinStore, _) = try makeRouter()
        #expect(router.route == .createPIN)
        try pinStore.setPIN("1234")
        router.pinCreated()
        #expect(router.route == .setup(editing: nil))
        #expect(!router.keepsScreenAwake)
    }

    @Test func pinButNoSessionShowsPINPadBeforeSetup() throws {
        let (router, _, _) = try makeRouter(pin: "1234")
        #expect(router.route == .unlock)
        for digit in [1, 2, 3, 4] { router.gate.enter(digit: digit) }
        router.unlocked()
        #expect(router.route == .setup(editing: nil))
    }

    @Test func runningSessionGoesStraightToGuests() throws {
        let (router, _, _) = try makeRouter(pin: "1234", current: session)
        #expect(router.route == .guest(session))
        #expect(router.guestModel?.session == session)
        #expect(router.keepsScreenAwake)
    }

    @Test func startingASessionHandsOverToGuests() throws {
        let (router, _, sessionStore) = try makeRouter(pin: "1234")
        router.unlocked()
        try sessionStore.save(session)
        #expect(router.route == .setup(editing: session))   // Saved but reminder still showing.
        router.sessionStarted(session)
        #expect(router.route == .guest(session))
        #expect(router.guestModel?.session == session)
        #expect(router.keepsScreenAwake)
    }

    @Test func gateOpensOnlyOverGuestsAndCancelReturns() throws {
        let (router, _, _) = try makeRouter(pin: "1234")
        router.presentGate()
        #expect(!router.isGatePresented)   // Nothing to gate on the unlock screen.

        let (guestRouter, _, _) = try makeRouter(pin: "1234", current: session)
        guestRouter.presentGate()
        #expect(guestRouter.isGatePresented)
        guestRouter.dismissGate()
        #expect(!guestRouter.isGatePresented)
        #expect(guestRouter.route == .guest(session))
    }

    @Test func unlockingMidEventEditsTheRunningSession() throws {
        let (router, _, sessionStore) = try makeRouter(pin: "1234", current: session)
        let guestModel = router.guestModel
        let visit = router.setupVisit
        router.presentGate()
        router.unlocked()
        #expect(!router.isGatePresented)
        #expect(router.route == .setup(editing: session))
        #expect(router.setupVisit != visit)

        var edited = session
        edited.photoCount = 5
        try sessionStore.save(edited)
        router.sessionStarted(edited)
        #expect(router.route == .guest(edited))
        #expect(router.guestModel === guestModel)          // Same flow, updated in place.
        #expect(router.guestModel?.session.photoCount == 5)
    }

    @Test func backToGuestsWithoutChanges() throws {
        let (router, _, _) = try makeRouter(pin: "1234", current: session)
        router.unlocked()
        router.returnToGuests()
        #expect(router.route == .guest(session))
    }

    @Test func backToGuestsIgnoredWithoutSession() throws {
        let (router, _, _) = try makeRouter(pin: "1234")
        router.unlocked()
        router.returnToGuests()
        #expect(router.route == .setup(editing: nil))
    }

    @Test func endingTheSessionStaysInSetup() throws {
        let (router, _, sessionStore) = try makeRouter(pin: "1234", current: session)
        router.unlocked()
        try sessionStore.endSession()
        router.sessionEnded()
        #expect(router.route == .setup(editing: nil))
        #expect(router.guestModel == nil)
        #expect(!router.keepsScreenAwake)
    }

    @Test func openingTheGateMidCountdownResetsTheTurn() async throws {
        let (router, _, _) = try makeRouter(pin: "1234", current: session)
        let model = try #require(router.guestModel)
        model.start()
        for _ in 0..<100 where model.state == .attract { await Task.yield() }
        guard case .countdown = model.state else { Issue.record("Countdown never started: \(model.state)"); return }
        let countdown = model.flowTask
        router.presentGate()
        #expect(model.state == .attract)
        await countdown?.value                      // The cancelled countdown ends without capturing.
        #expect(model.state == .attract)
        #expect(router.isGatePresented)
    }

    @Test func gateAttemptsPersistAcrossPresentations() throws {
        let (router, _, _) = try makeRouter(pin: "1234", current: session)
        router.presentGate()
        for digit in [0, 0, 0, 0] { router.gate.enter(digit: digit) }
        router.dismissGate()
        router.presentGate()
        #expect(router.gate.failedAttempts == 1)
    }
}
