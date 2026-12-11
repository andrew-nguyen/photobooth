import Foundation
import Testing
@testable import Photobooth

@MainActor
struct GateLockoutPersistenceTests {
    let clock = GateClock()
    let store = InMemoryGateLockoutStore()

    private func makeModel() -> AdminGateModel {
        AdminGateModel(verify: { $0 == "1234" }, now: { [clock] in clock.now }, store: store)
    }

    private func lockOut(_ model: AdminGateModel) {
        for _ in 0..<Constants.Admin.maxPINAttempts {
            for digit in [9, 9, 9, 9] { model.enter(digit: digit) }
        }
    }

    @Test func lockoutSurvivesRelaunch() {
        lockOut(makeModel())
        let relaunched = makeModel()
        #expect(relaunched.isLockedOut)
        #expect(relaunched.enter(digit: 1) == .lockedOut)
        clock.advance(Constants.Admin.lockoutDuration)
        relaunched.refreshLockout()
        #expect(!relaunched.isLockedOut)
        #expect(relaunched.failedAttempts == 0)
        #expect(store.record == .clear)
    }

    @Test func attemptCountSurvivesRelaunch() {
        let model = makeModel()
        for digit in [9, 9, 9, 9] { model.enter(digit: digit) }
        #expect(makeModel().failedAttempts == 1)
        for digit in [1, 2, 3, 4] { model.enter(digit: digit) }
        #expect(makeModel().failedAttempts == 0)
    }

    @Test func clockMovingBackwardsNeverUnlocksEarlyAndIsCapped() {
        lockOut(makeModel())
        clock.advance(-3600)   // The wall clock jumps back an hour.
        let relaunched = makeModel()
        #expect(relaunched.isLockedOut)
        #expect(relaunched.lockoutSecondsRemaining <= Int(Constants.Admin.lockoutDuration))
        clock.advance(Constants.Admin.lockoutDuration)
        relaunched.refreshLockout()
        #expect(!relaunched.isLockedOut)
    }

    @Test func userDefaultsStoreRoundTrips() throws {
        let suite = "photobooth-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UserDefaultsGateLockoutStore(defaults: defaults)
        #expect(store.load() == .clear)
        let record = GateLockoutRecord(failedAttempts: 5, lockedUntil: Date(timeIntervalSince1970: 123))
        store.save(record)
        #expect(UserDefaultsGateLockoutStore(defaults: defaults).load() == record)
        store.save(.clear)
        #expect(store.load() == .clear)
    }
}
