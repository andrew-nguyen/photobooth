import Foundation
import Testing
@testable import Photobooth

/// Secret storage whose reads fail (a Keychain error), optionally recovering later.
final class FailingSecretStorage: SecretStorage {
    var failsReads = true
    private let inner = InMemorySecretStorage()

    func read(account: String) throws -> Data? {
        if failsReads { throw SecretStorageError.keychain(status: -25308) }
        return try inner.read(account: account)
    }
    func write(_ data: Data, account: String) throws { try inner.write(data, account: account) }
    func delete(account: String) throws { try inner.delete(account: account) }
}

@MainActor
struct PINStateTests {
    @Test func readErrorFailsClosedNotAbsent() {
        let store = KeychainPINStore(storage: FailingSecretStorage())
        #expect(store.state == .unavailable)
        #expect(!store.hasPIN)
        #expect(throws: PINStoreError.storageUnavailable) { try store.setPIN("1234") }
    }

    @Test func retryRecoversOnceStorageWorks() throws {
        let storage = FailingSecretStorage()
        let store = KeychainPINStore(storage: storage)
        storage.failsReads = false
        store.refresh()
        #expect(store.state == .absent)
        try store.setPIN("1234")
        #expect(store.state == .present)
    }

    @Test func garbageRecordIsUnreadableAndCanBeErased() throws {
        let storage = InMemorySecretStorage()
        try storage.write(Data("garbage".utf8), account: Constants.PIN.keychainAccount)
        let store = KeychainPINStore(storage: storage)
        #expect(store.state == .unreadable)
        #expect(throws: PINStoreError.storageUnavailable) { try store.setPIN("1234") }   // No silent overwrite.
        try store.erase()
        #expect(store.state == .absent)
        #expect(try storage.read(account: Constants.PIN.keychainAccount) == nil)
    }

    @Test func confirmationPhraseMustBeTyped() {
        #expect(ResetConfirmation.matches("RESET"))
        #expect(ResetConfirmation.matches(" reset "))
        #expect(!ResetConfirmation.matches(""))
        #expect(!ResetConfirmation.matches("RESE"))
    }
}

@MainActor
struct RouterRecoveryTests {
    let session = SessionConfig(eventName: "Gala", albumName: "Gala", backdropID: "x")
    let services = AppServices.fakes()

    private func router(pinStore: KeychainPINStore, sessionStore: InMemorySessionStore,
                        now: @escaping () -> Date = Date.init) -> AppRouter {
        AppRouter(pinStore: pinStore, sessionStore: sessionStore,
                  makeGuestModel: { [services] in services.makeGuestFlowModel(session: $0) }, now: now)
    }

    @Test func storageErrorShowsRetryScreenNeverCreatePIN() {
        let storage = FailingSecretStorage()
        let router = router(pinStore: KeychainPINStore(storage: storage), sessionStore: InMemorySessionStore())
        #expect(router.route == .pinUnavailable)
        router.retrySecureStorage()
        #expect(router.route == .pinUnavailable)
        storage.failsReads = false
        router.retrySecureStorage()
        #expect(router.route == .createPIN)
    }

    @Test func resetPhotoboothErasesEverythingAndReturnsToCreatePIN() throws {
        let storage = InMemorySecretStorage()
        try storage.write(Data("garbage".utf8), account: Constants.PIN.keychainAccount)
        let sessions = InMemorySessionStore(current: session, recents: [session])
        let router = router(pinStore: KeychainPINStore(storage: storage), sessionStore: sessions)
        #expect(router.route == .guest(session))     // Guests keep the running event.
        router.presentGate()
        #expect(router.pinState == .unreadable)      // The hot zone shows the recovery screen.
        try router.resetPhotobooth()
        #expect(router.route == .createPIN)
        #expect(sessions.current == nil)
        #expect(sessions.recents.isEmpty)
        #expect(router.guestModel == nil)
    }

    @Test func resetIsRefusedWhileThePINIsReadable() throws {
        let pinStore = KeychainPINStore(storage: InMemorySecretStorage())
        try pinStore.setPIN("1234")
        let sessions = InMemorySessionStore(current: session, recents: [session])
        let router = router(pinStore: pinStore, sessionStore: sessions)
        try router.resetPhotobooth()
        #expect(pinStore.state == .present)
        #expect(sessions.current == session)
    }
}
