import Foundation
import Testing
@testable import Photobooth

@MainActor
final class RouterClock {
    var now = Date(timeIntervalSince1970: 3_000_000)
}

@MainActor
struct RouterIdleTests {
    let session = SessionConfig(eventName: "Gala", albumName: "Gala", backdropID: "x")
    let services = AppServices.fakes()
    let clock = RouterClock()

    private func makeRouter(current: SessionConfig?) throws -> (AppRouter, KeychainPINStore, InMemorySessionStore) {
        let pinStore = KeychainPINStore(storage: InMemorySecretStorage())
        let sessionStore = InMemorySessionStore(current: current, recents: current.map { [$0] } ?? [])
        let router = AppRouter(pinStore: pinStore, sessionStore: sessionStore,
                               makeGuestModel: { [services] in services.makeGuestFlowModel(session: $0) },
                               now: { [clock] in clock.now }, sleep: { _ in try Task.checkCancellation() })
        return (router, pinStore, sessionStore)
    }

    @Test func creatingThePINGoesStraightToSetupWithoutThePINPad() throws {
        let (router, pinStore, _) = try makeRouter(current: nil)
        #expect(router.route == .createPIN)
        let model = router.makeCreatePINModel()
        for digit in [2, 4, 6, 8, 2, 4, 6, 8] { model.enter(digit: digit) }
        #expect(pinStore.hasPIN)
        // Same update as the PIN being stored: the route never passes through `.unlock`.
        #expect(router.route == .setup(editing: nil))
        #expect(router.isAdminUnlocked)
    }

    @Test func laterLaunchWithoutSessionStillAsksForThePIN() throws {
        let (router, pinStore, _) = try makeRouter(current: nil)
        try pinStore.setPIN("1234")
        #expect(router.route == .unlock)
    }

    @Test func idlePINPadClosesBackToGuests() throws {
        let (router, pinStore, _) = try makeRouter(current: session)
        try pinStore.setPIN("1234")
        router.presentGate()
        clock.now += Constants.Admin.gateIdleTimeout - 1
        #expect(!router.checkAdminIdle())
        router.registerInteraction()
        clock.now += Constants.Admin.gateIdleTimeout
        #expect(router.checkAdminIdle())
        #expect(!router.isGatePresented)
        #expect(router.route == .guest(session))
    }

    @Test func idleSetupDuringASessionReturnsToGuestsWithoutSaving() throws {
        let (router, pinStore, sessionStore) = try makeRouter(current: session)
        try pinStore.setPIN("1234")
        router.presentGate()
        router.unlocked()
        #expect(router.route == .setup(editing: session))
        clock.now += Constants.Admin.setupIdleTimeout - 1
        #expect(!router.checkAdminIdle())
        clock.now += 1
        #expect(router.checkAdminIdle())
        #expect(router.route == .guest(session))
        #expect(sessionStore.current == session)
    }

    @Test func idleSetupWithoutASessionStaysPut() throws {
        let (router, pinStore, _) = try makeRouter(current: nil)
        try pinStore.setPIN("1234")
        router.unlocked()
        clock.now += Constants.Admin.setupIdleTimeout * 2
        #expect(!router.checkAdminIdle())
        #expect(router.route == .setup(editing: nil))
    }

    @Test func guestRouteAlwaysHasAModel() throws {
        let (router, pinStore, sessionStore) = try makeRouter(current: nil)
        try pinStore.setPIN("1234")
        try sessionStore.save(session)   // Saved behind the router's back: no `sessionStarted`.
        #expect(router.route == .guest(session))
        #expect(router.guestModel == nil)
        let model = router.guestModel(for: session)
        #expect(model.session == session)
        #expect(router.guestModel(for: session) === model)
    }

    @Test func idleMonitorStopsWhenCancelled() async throws {
        let (router, _, _) = try makeRouter(current: nil)
        let task = Task { await router.monitorAdminIdle() }
        task.cancel()
        await task.value   // Returns rather than looping forever.
    }
}
