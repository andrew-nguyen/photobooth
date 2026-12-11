import Foundation

/// The admin gate's wrong-attempt count and lockout deadline, as persisted between launches.
/// Not secret (no PIN material), so UserDefaults is an acceptable home.
struct GateLockoutRecord: Equatable, Sendable {
    var failedAttempts: Int
    /// Wall-clock end of the lockout, or `nil` when not locked out.
    var lockedUntil: Date?

    static let clear = GateLockoutRecord(failedAttempts: 0, lockedUntil: nil)
}

/// Where the gate keeps `GateLockoutRecord` so a relaunch can't clear a lockout.
protocol GateLockoutStore: AnyObject {
    func load() -> GateLockoutRecord
    func save(_ record: GateLockoutRecord)
}

/// `GateLockoutStore` in `UserDefaults`.
final class UserDefaultsGateLockoutStore: GateLockoutStore {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> GateLockoutRecord {
        let attempts = max(0, defaults.integer(forKey: Constants.Admin.lockoutAttemptsKey))
        let deadline = defaults.object(forKey: Constants.Admin.lockoutUntilKey) as? Date
        return GateLockoutRecord(failedAttempts: attempts, lockedUntil: deadline)
    }

    func save(_ record: GateLockoutRecord) {
        defaults.set(record.failedAttempts, forKey: Constants.Admin.lockoutAttemptsKey)
        if let deadline = record.lockedUntil {
            defaults.set(deadline, forKey: Constants.Admin.lockoutUntilKey)
        } else {
            defaults.removeObject(forKey: Constants.Admin.lockoutUntilKey)
        }
    }
}

/// `GateLockoutStore` in memory, for tests and previews.
final class InMemoryGateLockoutStore: GateLockoutStore {
    private(set) var record: GateLockoutRecord

    init(record: GateLockoutRecord = .clear) {
        self.record = record
    }

    func load() -> GateLockoutRecord { record }
    func save(_ record: GateLockoutRecord) { self.record = record }
}
