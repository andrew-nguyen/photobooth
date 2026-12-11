import Foundation
import Testing
@testable import Photobooth

func makeTemporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("photobooth-tests-\(UUID().uuidString)", isDirectory: true)
}

@MainActor
struct SessionStoreTests {
    let directory = makeTemporaryDirectory()

    private func session(_ name: String) -> SessionConfig {
        SessionConfig(eventName: name, albumName: name, backdropID: "x")
    }

    @Test func emptyWhenNoFile() throws {
        let store = FileSessionStore(directory: directory)
        try store.load()
        #expect(store.current == nil)
        #expect(store.recents.isEmpty)
    }

    @Test func savePersistsAcrossInstances() throws {
        let store = FileSessionStore(directory: directory)
        let gala = session("Gala")
        try store.save(gala)
        let reloaded = FileSessionStore(directory: directory)
        try reloaded.load()
        #expect(reloaded.current == gala)
        #expect(reloaded.recents == [gala])
    }

    @Test func recentsAreNewestFirstDedupedAndCapped() throws {
        let store = FileSessionStore(directory: directory)
        let sessions = (1...12).map { session("Event \($0)") }
        for item in sessions { try store.save(item) }
        try store.save(sessions[11])   // re-saving the newest must not duplicate it
        #expect(store.recents.count == Constants.Session.maxRecentSessions)
        #expect(store.recents.first == sessions[11])
        #expect(Set(store.recents.map(\.id)).count == store.recents.count)
        #expect(!store.recents.contains(sessions[0]))
    }

    @Test func endSessionKeepsRecents() throws {
        let store = FileSessionStore(directory: directory)
        try store.save(session("Gala"))
        try store.endSession()
        let reloaded = FileSessionStore(directory: directory)
        try reloaded.load()
        #expect(reloaded.current == nil)
        #expect(reloaded.recents.count == 1)
    }

    @Test func copyOfRecentHasNewIdAndToday() {
        let today = Date(timeIntervalSince1970: 1_900_000_000)
        let store = FileSessionStore(directory: directory, now: { today })
        let old = session("Old")
        let copy = store.copyOfRecent(old)
        #expect(copy.id != old.id)
        #expect(copy.eventDate == today)
        #expect(copy.eventName == "Old")
    }

    @Test func corruptFileThrowsReadFailed() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: directory.appendingPathComponent(Constants.Session.storeFileName))
        let store = FileSessionStore(directory: directory)
        #expect(throws: SessionStoreError.self) { try store.load() }
    }

    @Test func inMemoryStoreBehavesTheSame() throws {
        let store = InMemorySessionStore()
        try store.save(session("A"))
        try store.save(session("B"))
        #expect(store.recents.map(\.eventName) == ["B", "A"])
        try store.endSession()
        #expect(store.current == nil)
    }
}

@MainActor
struct PINStoreTests {
    let storage = InMemorySecretStorage()

    @Test func firstRunHasNoPIN() {
        #expect(!KeychainPINStore(storage: storage).hasPIN)
    }

    @Test func setAndVerify() throws {
        let store = KeychainPINStore(storage: storage)
        try store.setPIN("1234")
        #expect(store.hasPIN)
        #expect(try store.verify("1234"))
        #expect(try !store.verify("4321"))
        #expect(KeychainPINStore(storage: storage).hasPIN)
    }

    @Test func storedRecordIsSaltedHashNotPlainText() throws {
        let store = KeychainPINStore(storage: storage, account: "pin")
        try store.setPIN("1234")
        let data = try #require(try storage.read(account: "pin"))
        #expect(!String(decoding: data, as: UTF8.self).contains("1234"))
        let record = try JSONDecoder().decode(PINRecord.self, from: data)
        #expect(record.salt.count == Constants.PIN.saltLength)
        #expect(record.hash.count == 32)
        #expect(record.matches("1234"))
    }

    @Test func samePINGetsDifferentSalts() {
        let first = PINRecord.make(pin: "0000")
        let second = PINRecord.make(pin: "0000")
        #expect(first.salt != second.salt)
        #expect(first.hash != second.hash)
    }

    @Test(arguments: ["123", "12345", "12a4", "", "١٢٣٤", " 123"])
    func rejectsBadFormats(pin: String) {
        let store = KeychainPINStore(storage: storage)
        #expect(throws: PINStoreError.invalidFormat) { try store.setPIN(pin) }
        #expect(!store.hasPIN)
    }

    @Test func changeRequiresCurrentPIN() throws {
        let store = KeychainPINStore(storage: storage)
        try store.setPIN("1111")
        #expect(throws: PINStoreError.incorrectPIN) { try store.changePIN(current: "9999", new: "2222") }
        try store.changePIN(current: "1111", new: "2222")
        #expect(try store.verify("2222"))
        #expect(try !store.verify("1111"))
    }

    @Test func corruptRecordThrows() throws {
        try storage.write(Data("garbage".utf8), account: Constants.PIN.keychainAccount)
        let store = KeychainPINStore(storage: storage)
        #expect(throws: PINStoreError.corruptRecord) { try store.verify("1234") }
    }

    @Test func keychainRoundTrip() throws {
        let keychain = KeychainSecretStorage(service: "com.photobooth.app.tests.\(UUID().uuidString)")
        defer { try? keychain.delete(account: "test") }
        try keychain.write(Data("one".utf8), account: "test")
        try keychain.write(Data("two".utf8), account: "test")
        #expect(try keychain.read(account: "test") == Data("two".utf8))
        try keychain.delete(account: "test")
        #expect(try keychain.read(account: "test") == nil)
    }
}
