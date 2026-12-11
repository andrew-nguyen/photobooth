import Foundation
import Observation

/// PIN entry for the admin gate, with wrong-attempt counting and a timed lockout.
///
/// Owned by the router so attempts and lockouts survive closing and reopening the PIN pad, and
/// persisted through `GateLockoutStore` so they survive a relaunch too. The deadline is wall-clock
/// time; if the clock moves backwards the remaining wait is capped at one lockout length (never
/// unlocking early, never locking for longer than the configured duration). The clock is injected
/// so lockout timing is unit-testable.
@MainActor
@Observable
final class AdminGateModel {
    enum Outcome: Equatable {
        /// Digit accepted; keep typing.
        case pending
        /// The PIN matched. Entry is cleared.
        case unlocked
        /// Wrong PIN: shake and clear.
        case rejected
        /// Locked out (either just now or already): input ignored.
        case lockedOut
        /// The PIN could not be checked (secure storage failed).
        case failed
    }

    /// Digits typed so far (never logged).
    private(set) var entry = ""
    private(set) var failedAttempts = 0
    private(set) var lockedUntil: Date?
    /// Increments on every rejection; drive the shake animation from it.
    private(set) var shakeCount = 0
    /// Plain-language status under the dots, e.g. "Wrong PIN. 3 tries left."
    private(set) var message: String?

    @ObservationIgnored private let verify: (String) throws -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let maxAttempts: Int
    @ObservationIgnored private let lockoutDuration: TimeInterval
    @ObservationIgnored private let pinLength: Int
    @ObservationIgnored private let store: GateLockoutStore

    init(
        verify: @escaping (String) throws -> Bool,
        now: @escaping () -> Date = Date.init,
        store: GateLockoutStore = InMemoryGateLockoutStore(),
        maxAttempts: Int = Constants.Admin.maxPINAttempts,
        lockoutDuration: TimeInterval = Constants.Admin.lockoutDuration,
        pinLength: Int = Constants.PIN.length
    ) {
        self.verify = verify
        self.now = now
        self.store = store
        self.maxAttempts = maxAttempts
        self.lockoutDuration = lockoutDuration
        self.pinLength = pinLength
        let saved = store.load()
        failedAttempts = min(max(0, saved.failedAttempts), maxAttempts)
        lockedUntil = saved.lockedUntil
        refreshLockout()
    }

    /// Whether input is blocked right now. Pure read; `refreshLockout()` resets the attempt count
    /// once the lockout has expired.
    var isLockedOut: Bool {
        guard let lockedUntil else { return false }
        return now() < lockedUntil
    }

    /// Whole seconds left in the lockout (rounded up), 0 when not locked out.
    var lockoutSecondsRemaining: Int {
        guard let lockedUntil else { return 0 }
        let remaining = min(lockedUntil.timeIntervalSince(now()), lockoutDuration)
        return max(0, Int(remaining.rounded(.up)))
    }

    var attemptsRemaining: Int { max(0, maxAttempts - failedAttempts) }

    /// Ends an expired lockout (attempts reset, message clears), and pulls a deadline that lies
    /// more than one lockout length ahead (the clock moved backwards) back to one lockout length.
    func refreshLockout() {
        guard let lockedUntil else { return }
        let current = now()
        let latestAllowed = current.addingTimeInterval(lockoutDuration)
        if lockedUntil > latestAllowed {
            self.lockedUntil = latestAllowed
            persist()
            return
        }
        guard current >= lockedUntil else { return }
        self.lockedUntil = nil
        failedAttempts = 0
        message = nil
        persist()
    }

    /// Clears typed digits (e.g. when the pad opens). Keeps attempts and lockout.
    func clearEntry() {
        entry = ""
        if !isLockedOut { message = nil }
    }

    func deleteLast() {
        guard !entry.isEmpty else { return }
        entry.removeLast()
    }

    /// Adds a digit; on the last digit, checks the PIN.
    @discardableResult
    func enter(digit: Int) -> Outcome {
        refreshLockout()
        guard !isLockedOut else { return .lockedOut }
        guard (0...9).contains(digit), entry.count < pinLength else { return .pending }
        entry.append(String(digit))
        return entry.count == pinLength ? check() : .pending
    }

    private func check() -> Outcome {
        let candidate = entry
        entry = ""
        do {
            if try verify(candidate) {
                failedAttempts = 0
                message = nil
                persist()
                return .unlocked
            }
        } catch {
            AppLog.pin.error("PIN check failed: \(error.localizedDescription, privacy: .public)")
            message = (error as? UserFacingError)?.userMessage ?? "The PIN could not be checked. Please try again."
            return .failed
        }
        return reject()
    }

    private func reject() -> Outcome {
        failedAttempts += 1
        shakeCount += 1
        AppLog.pin.notice("Wrong admin PIN (attempt \(self.failedAttempts, privacy: .public))")
        guard failedAttempts >= maxAttempts else {
            let left = attemptsRemaining
            message = "Wrong PIN. \(left) \(left == 1 ? "try" : "tries") left."
            persist()
            return .rejected
        }
        lockedUntil = now().addingTimeInterval(lockoutDuration)
        message = nil
        persist()
        return .lockedOut
    }

    private func persist() {
        store.save(GateLockoutRecord(failedAttempts: failedAttempts, lockedUntil: lockedUntil))
    }
}
