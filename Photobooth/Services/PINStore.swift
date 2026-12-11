import CryptoKit
import Foundation
import Observation
import Security

/// What is known about the stored admin PIN.
enum PINState: Equatable, Sendable {
    /// Secure storage could not be read (e.g. a Keychain error). Fail closed: never offer Create PIN.
    case unavailable
    /// No PIN has been set: first launch (or after "Reset Photobooth").
    case absent
    /// A readable PIN record exists.
    case present
    /// A record exists but can't be decoded. Nobody can unlock; only "Reset Photobooth" recovers.
    case unreadable
}

/// The admin PIN: set on first launch, verified by the admin gate, changeable in settings.
@MainActor
protocol PINStore: AnyObject {
    /// Drives routing: Create PIN only for `.absent`; plain recovery screens for the failure states.
    var state: PINState { get }
    /// Re-reads secure storage (the "Retry" button on the storage-unavailable screen).
    func refresh()
    /// Stores a new PIN. Throws `PINStoreError.invalidFormat` unless it is exactly 4 digits.
    func setPIN(_ pin: String) throws
    /// Whether `pin` matches the stored PIN. Throws only if secure storage fails or the record is unreadable.
    func verify(_ pin: String) throws -> Bool
    /// Replaces the PIN after checking the current one (`PINStoreError.incorrectPIN` if wrong).
    func changePIN(current: String, new: String) throws
    /// Deletes the PIN record. Only for "Reset Photobooth" when the record is unreadable.
    func erase() throws
}

extension PINStore {
    var hasPIN: Bool { state == .present }
}

enum PINStoreError: Error, Equatable, UserFacingError {
    case invalidFormat
    case incorrectPIN
    case corruptRecord
    case storageUnavailable

    var userMessage: String {
        switch self {
        case .invalidFormat: "The PIN must be exactly \(Constants.PIN.length) digits."
        case .incorrectPIN: "That PIN is not correct."
        case .corruptRecord: "The saved PIN could not be read."
        case .storageUnavailable: "Secure storage isn't available right now. Please try again."
        }
    }
}

/// A salted SHA-256 PIN hash. This is what is stored; the PIN itself never is.
struct PINRecord: Codable, Equatable {
    let salt: Data
    let hash: Data

    /// Hashes `pin` with a fresh random salt.
    static func make(pin: String, salt: Data = PINRecord.randomSalt()) -> PINRecord {
        PINRecord(salt: salt, hash: digest(pin: pin, salt: salt))
    }

    /// Constant-time comparison of `pin`'s hash with the stored hash.
    func matches(_ pin: String) -> Bool {
        let candidate = Self.digest(pin: pin, salt: salt)
        guard candidate.count == hash.count else { return false }
        return zip(candidate, hash).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    static func digest(pin: String, salt: Data) -> Data {
        Data(SHA256.hash(data: salt + Data(pin.utf8)))
    }

    static func randomSalt(length: Int = Constants.PIN.saltLength) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<length).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    /// Whether `pin` has the allowed format: exactly 4 ASCII digits.
    static func isValidFormat(_ pin: String) -> Bool {
        pin.count == Constants.PIN.length && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Decodes a stored record, or `nil` if the bytes are not a well-formed record.
    static func decode(_ data: Data) -> PINRecord? {
        guard let record = try? JSONDecoder().decode(PINRecord.self, from: data),
              record.salt.count == Constants.PIN.saltLength, record.hash.count == SHA256.byteCount else { return nil }
        return record
    }
}

/// `PINStore` that keeps a `PINRecord` in a `SecretStorage` (the Keychain in the app).
@MainActor
@Observable
final class KeychainPINStore: PINStore {
    private(set) var state: PINState = .unavailable

    @ObservationIgnored private let storage: SecretStorage
    @ObservationIgnored private let account: String

    init(storage: SecretStorage = KeychainSecretStorage(), account: String = Constants.PIN.keychainAccount) {
        self.storage = storage
        self.account = account
        refresh()
    }

    func refresh() {
        do {
            guard let data = try storage.read(account: account) else {
                state = .absent
                return
            }
            state = PINRecord.decode(data) == nil ? .unreadable : .present
            if state == .unreadable { AppLog.pin.error("Stored PIN record is unreadable") }
        } catch {
            // Already logged by storage. Fail closed: an unreadable Keychain must never look like "no PIN".
            state = .unavailable
        }
    }

    func setPIN(_ pin: String) throws {
        guard PINRecord.isValidFormat(pin) else { throw PINStoreError.invalidFormat }
        // Only a known-empty or known-good slot may be written; never overwrite what we couldn't read.
        guard state == .absent || state == .present else { throw PINStoreError.storageUnavailable }
        let data = try JSONEncoder().encode(PINRecord.make(pin: pin))
        try storage.write(data, account: account)
        state = .present
        AppLog.pin.info("Admin PIN set")
    }

    func verify(_ pin: String) throws -> Bool {
        guard PINRecord.isValidFormat(pin) else { return false }
        guard let data = try storage.read(account: account) else {
            state = .absent
            return false
        }
        guard let record = PINRecord.decode(data) else {
            AppLog.pin.error("Stored PIN record is unreadable")
            state = .unreadable
            throw PINStoreError.corruptRecord
        }
        return record.matches(pin)
    }

    func changePIN(current: String, new: String) throws {
        guard try verify(current) else { throw PINStoreError.incorrectPIN }
        try setPIN(new)
    }

    func erase() throws {
        try storage.delete(account: account)
        state = .absent
        AppLog.pin.notice("Admin PIN record erased")
    }
}
