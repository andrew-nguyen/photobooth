import Foundation
import Testing
@testable import Photobooth

@MainActor
final class GateClock {
    var now = Date(timeIntervalSince1970: 2_000_000)
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor
struct AdminGateModelTests {
    let clock = GateClock()

    private func makeModel(pin: String = "1234", verifyError: Error? = nil) -> AdminGateModel {
        AdminGateModel(
            verify: { candidate in
                if let verifyError { throw verifyError }
                return candidate == pin
            },
            now: { [clock] in clock.now })
    }

    private func type(_ digits: String, into model: AdminGateModel) -> AdminGateModel.Outcome {
        var outcome = AdminGateModel.Outcome.pending
        for character in digits { outcome = model.enter(digit: Int(String(character))!) }
        return outcome
    }

    @Test func correctPINUnlocks() {
        let model = makeModel()
        #expect(type("123", into: model) == .pending)
        #expect(model.entry.count == 3)
        #expect(type("4", into: model) == .unlocked)
        #expect(model.entry.isEmpty)
        #expect(model.failedAttempts == 0)
    }

    @Test func wrongPINShakesClearsAndCounts() {
        let model = makeModel()
        #expect(type("0000", into: model) == .rejected)
        #expect(model.entry.isEmpty)
        #expect(model.shakeCount == 1)
        #expect(model.failedAttempts == 1)
        #expect(model.message == "Wrong PIN. 4 tries left.")
    }

    @Test func deleteRemovesLastDigit() {
        let model = makeModel()
        _ = type("12", into: model)
        model.deleteLast()
        #expect(model.entry == "1")
        model.deleteLast()
        model.deleteLast()
        #expect(model.entry.isEmpty)
    }

    @Test func fiveWrongTriesLockOutForThirtySeconds() {
        let model = makeModel()
        for _ in 1..<Constants.Admin.maxPINAttempts { #expect(type("9999", into: model) == .rejected) }
        #expect(model.message == "Wrong PIN. 1 try left.")
        #expect(type("9999", into: model) == .lockedOut)
        #expect(model.isLockedOut)
        #expect(model.lockoutSecondsRemaining == 30)
        // Even the right PIN is ignored during the lockout.
        #expect(model.enter(digit: 1) == .lockedOut)
        #expect(model.entry.isEmpty)
        clock.advance(10.5)
        #expect(model.lockoutSecondsRemaining == 20)
        #expect(model.isLockedOut)
    }

    @Test func lockoutExpiresAndAttemptsReset() {
        let model = makeModel()
        for _ in 0..<Constants.Admin.maxPINAttempts { _ = type("9999", into: model) }
        clock.advance(Constants.Admin.lockoutDuration)
        #expect(!model.isLockedOut)
        #expect(model.lockoutSecondsRemaining == 0)
        #expect(type("1234", into: model) == .unlocked)
        #expect(model.failedAttempts == 0)
        #expect(model.lockedUntil == nil)
    }

    @Test func attemptsSurviveClearingEntry() {
        let model = makeModel()
        _ = type("0000", into: model)
        _ = type("12", into: model)
        model.clearEntry()   // Pad closed and reopened.
        #expect(model.entry.isEmpty)
        #expect(model.failedAttempts == 1)
    }

    @Test func storageFailureIsReportedNotCounted() {
        let model = makeModel(verifyError: PINStoreError.corruptRecord)
        #expect(type("1234", into: model) == .failed)
        #expect(model.failedAttempts == 0)
        #expect(model.message == PINStoreError.corruptRecord.userMessage)
    }

    @Test func ignoresInvalidDigits() {
        let model = makeModel()
        #expect(model.enter(digit: 10) == .pending)
        #expect(model.enter(digit: -1) == .pending)
        #expect(model.entry.isEmpty)
    }
}

@MainActor
struct AdminPINSetupModelTests {
    let store = KeychainPINStore(storage: InMemorySecretStorage())

    private func type(_ digits: String, into model: PINSetupModel) {
        for character in digits { model.enter(digit: Int(String(character))!) }
    }

    @Test func createRequiresMatchingEntries() throws {
        let model = PINSetupModel(purpose: .create, pinStore: store)
        #expect(model.step == .new)
        type("2468", into: model)
        #expect(model.step == .confirm)
        type("2469", into: model)
        #expect(model.step == .new)
        #expect(model.shakeCount == 1)
        #expect(model.message != nil)
        #expect(!store.hasPIN)
        type("2468", into: model)
        type("2468", into: model)
        #expect(model.step == .done)
        #expect(try store.verify("2468"))
    }

    @Test func changeChecksCurrentPINFirst() throws {
        try store.setPIN("1111")
        let model = PINSetupModel(purpose: .change, pinStore: store)
        #expect(model.step == .current)
        type("0000", into: model)
        #expect(model.step == .current)
        #expect(model.shakeCount == 1)
        type("1111", into: model)
        #expect(model.step == .new)
        type("2222", into: model)
        type("2222", into: model)
        #expect(model.step == .done)
        #expect(try store.verify("2222"))
        #expect(try store.verify("1111") == false)
    }

    @Test func startOverReturnsToFirstStep() {
        let model = PINSetupModel(purpose: .create, pinStore: store)
        type("1234", into: model)
        model.startOver()
        #expect(model.step == .new)
        #expect(model.entry.isEmpty)
    }
}
