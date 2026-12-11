import Foundation

/// Parses `backdrops.json` (`[{ "id", "name", "category", "file" }]`).
enum BackdropManifest {
    enum ParseError: Error, Equatable {
        case malformedJSON
    }

    /// Decodes the manifest. Entries with an unknown category, an empty id/file, a duplicate id,
    /// or (when `fileExists` is given) a missing image are skipped and logged, not fatal.
    static func parse(_ data: Data, fileExists: (String) -> Bool = { _ in true }) throws -> [Backdrop] {
        let entries: [BackdropManifestEntry]
        do {
            entries = try JSONDecoder().decode([BackdropManifestEntry].self, from: data)
        } catch {
            AppLog.backdrops.error("backdrops.json is malformed: \(error.localizedDescription, privacy: .public)")
            throw ParseError.malformedJSON
        }
        var seen = Set<String>()
        return entries.compactMap { entry in
            guard let backdrop = backdrop(from: entry, fileExists: fileExists), seen.insert(backdrop.id).inserted else {
                AppLog.backdrops.error("Skipping backdrop entry \(entry.id, privacy: .public)")
                return nil
            }
            return backdrop
        }
    }

    private static func backdrop(from entry: BackdropManifestEntry, fileExists: (String) -> Bool) -> Backdrop? {
        guard !entry.id.trimmed.isEmpty, !entry.file.trimmed.isEmpty,
              let category = BackdropCategory(rawValue: entry.category), category != .custom,
              fileExists(entry.file) else { return nil }
        let name = entry.name.trimmed.isEmpty ? entry.id : entry.name
        let fit = entry.fit.flatMap(BackdropFit.init(rawValue:)) ?? .fill
        return Backdrop(id: entry.id, name: name, category: category, source: .bundled(fileName: entry.file), fit: fit)
    }
}

/// Where bundled backdrop files are found. The app bundle in production; a folder in tests.
protocol BackdropResourceLocator: Sendable {
    /// Contents of `backdrops.json`, or `nil` if it is not bundled.
    func manifestData() -> Data?
    /// URL of a bundled file (flat resource name), or `nil` if missing.
    func url(forFile fileName: String) -> URL?
}

/// `BackdropResourceLocator` for an app bundle (resources are copied flat).
struct BundleBackdropResources: BackdropResourceLocator, @unchecked Sendable {
    let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func manifestData() -> Data? {
        guard let url = bundle.url(forResource: Constants.Backdrops.manifestName,
                                   withExtension: Constants.Backdrops.manifestExtension) else { return nil }
        do {
            return try Data(contentsOf: url)
        } catch {
            AppLog.backdrops.error("backdrops.json unreadable: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func url(forFile fileName: String) -> URL? {
        let name = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        return bundle.url(forResource: name, withExtension: ext.isEmpty ? nil : ext)
    }
}

/// `BackdropResourceLocator` reading from a plain folder (tests, tools).
struct DirectoryBackdropResources: BackdropResourceLocator {
    let directory: URL

    func manifestData() -> Data? {
        let url = directory.appendingPathComponent(
            "\(Constants.Backdrops.manifestName).\(Constants.Backdrops.manifestExtension)")
        return try? Data(contentsOf: url)
    }

    func url(forFile fileName: String) -> URL? {
        let url = directory.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
