import Foundation
import Observation

/// Holds the current session and the list of recent sessions.
@MainActor
protocol SessionStore: AnyObject {
    /// The running session, or `nil` when none has been started (or it was ended).
    var current: SessionConfig? { get }
    /// Most recent first, at most `Constants.Session.maxRecentSessions`, no duplicate ids.
    var recents: [SessionConfig] { get }

    /// Reads persisted state. Call once at launch; a missing file is not an error.
    func load() throws
    /// Makes `session` current and records it at the top of the recents list, then persists.
    func save(_ session: SessionConfig) throws
    /// Clears the current session (recents are kept), then persists.
    func endSession() throws
    /// Clears the current session and every recent one, then persists ("Reset Photobooth").
    func eraseAll() throws
    /// A copy of a recent session ready to tweak: new id, today's date.
    func copyOfRecent(_ session: SessionConfig) -> SessionConfig
}

/// The persisted shape of the session store.
struct SessionStoreSnapshot: Codable, Equatable {
    var current: SessionConfig?
    var recents: [SessionConfig]

    static let empty = SessionStoreSnapshot(current: nil, recents: [])

    /// A new snapshot with `session` current and moved to the top of recents.
    func saving(_ session: SessionConfig, limit: Int) -> SessionStoreSnapshot {
        let others = recents.filter { $0.id != session.id }
        return SessionStoreSnapshot(current: session, recents: Array(([session] + others).prefix(limit)))
    }

    /// A new snapshot with no current session.
    func endingSession() -> SessionStoreSnapshot {
        SessionStoreSnapshot(current: nil, recents: recents)
    }

    /// A copy safe to run: every session cleaned and clamped with `SessionConfig.validated()`
    /// (so e.g. a hand-edited `photoCount = 0` becomes 1), dropping any that can't be used,
    /// de-duplicating recents and capping them at `limit`.
    func validated(limit: Int = Constants.Session.maxRecentSessions) -> SessionStoreSnapshot {
        let cleanCurrent = current.flatMap { try? $0.validated() }
        var seen = Set<UUID>()
        let cleanRecents = recents.compactMap { try? $0.validated() }.filter { seen.insert($0.id).inserted }
        return SessionStoreSnapshot(current: cleanCurrent, recents: Array(cleanRecents.prefix(limit)))
    }

    /// Whether `validated()` had to drop anything.
    func dropsSessions(comparedTo cleaned: SessionStoreSnapshot) -> Bool {
        (current != nil && cleaned.current == nil) || cleaned.recents.count < recents.count
    }
}

enum SessionStoreError: Error, UserFacingError {
    case readFailed(underlying: Error)
    case writeFailed(underlying: Error)

    var userMessage: String {
        switch self {
        case .readFailed: "Saved sessions could not be read. You can set up a new session."
        case .writeFailed: "The session could not be saved. Please try again."
        }
    }
}

/// `SessionStore` backed by a JSON file in Application Support.
@MainActor
@Observable
final class FileSessionStore: SessionStore {
    private(set) var current: SessionConfig?
    private(set) var recents: [SessionConfig] = []

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let now: () -> Date

    /// - Parameters:
    ///   - directory: Folder for the JSON file (created on first save).
    ///   - now: Clock used when copying a recent session.
    init(directory: URL, now: @escaping () -> Date = Date.init) {
        self.fileURL = directory.appendingPathComponent(Constants.Session.storeFileName)
        self.now = now
    }

    /// The default location: Application Support.
    static func defaultDirectory(fileManager: FileManager = .default) throws -> URL {
        try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    func load() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            apply(.empty)
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let loaded = try JSONDecoder.sessionStore.decode(SessionStoreSnapshot.self, from: data)
            let cleaned = loaded.validated()
            if loaded.dropsSessions(comparedTo: cleaned) {
                AppLog.session.error("Session store held unusable sessions; they were skipped")
            }
            apply(cleaned)
        } catch {
            AppLog.session.error("Session store read failed: \(error.localizedDescription, privacy: .public)")
            throw SessionStoreError.readFailed(underlying: error)
        }
    }

    func save(_ session: SessionConfig) throws {
        try persist(snapshot.saving(session, limit: Constants.Session.maxRecentSessions))
    }

    func endSession() throws {
        try persist(snapshot.endingSession())
    }

    func eraseAll() throws {
        try persist(.empty)
    }

    func copyOfRecent(_ session: SessionConfig) -> SessionConfig {
        session.duplicatedForNewSession(now: now())
    }

    private var snapshot: SessionStoreSnapshot {
        SessionStoreSnapshot(current: current, recents: recents)
    }

    private func apply(_ snapshot: SessionStoreSnapshot) {
        current = snapshot.current
        recents = snapshot.recents
    }

    private func persist(_ next: SessionStoreSnapshot) throws {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder.sessionStore.encode(next)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            apply(next)
        } catch {
            AppLog.session.error("Session store write failed: \(error.localizedDescription, privacy: .public)")
            throw SessionStoreError.writeFailed(underlying: error)
        }
    }
}

extension JSONEncoder {
    static var sessionStore: JSONEncoder {
        // Default date strategy: round-trips `Date` exactly.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

extension JSONDecoder {
    static var sessionStore: JSONDecoder {
        JSONDecoder()
    }
}
