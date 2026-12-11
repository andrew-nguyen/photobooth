import Foundation
import Security

/// Minimal key-value storage for secrets. The Keychain in the app; in memory in tests.
protocol SecretStorage: AnyObject {
    func read(account: String) throws -> Data?
    func write(_ data: Data, account: String) throws
    func delete(account: String) throws
}

enum SecretStorageError: Error, Equatable, UserFacingError {
    case keychain(status: OSStatus)

    var userMessage: String { "The iPad's secure storage could not be used. Please try again." }
}

/// `SecretStorage` backed by generic-password Keychain items, this device only.
final class KeychainSecretStorage: SecretStorage {
    private let service: String

    init(service: String = Constants.PIN.keychainService) {
        self.service = service
    }

    func read(account: String) throws -> Data? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw logged(status, "read")
        }
    }

    func write(_ data: Data, account: String) throws {
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(baseQuery(account: account) as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw logged(updateStatus, "update") }
        let addQuery = baseQuery(account: account).merging(attributes) { _, new in new }
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw logged(addStatus, "add") }
    }

    func delete(account: String) throws {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw logged(status, "delete") }
    }

    private func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private func logged(_ status: OSStatus, _ operation: String) -> SecretStorageError {
        AppLog.pin.error("Keychain \(operation, privacy: .public) failed with status \(status, privacy: .public)")
        return .keychain(status: status)
    }
}

/// `SecretStorage` kept in memory. For tests and previews.
final class InMemorySecretStorage: SecretStorage {
    private var items: [String: Data] = [:]

    init(items: [String: Data] = [:]) {
        self.items = items
    }

    func read(account: String) throws -> Data? { items[account] }
    func write(_ data: Data, account: String) throws { items[account] = data }
    func delete(account: String) throws { items[account] = nil }
}
