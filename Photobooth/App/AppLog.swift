import os

/// Shared loggers, one per area. Never log guest contact details or PINs.
enum AppLog {
    static let app = Logger(subsystem: Constants.bundleID, category: "app")
    static let session = Logger(subsystem: Constants.bundleID, category: "session")
    static let pin = Logger(subsystem: Constants.bundleID, category: "pin")
    static let backdrops = Logger(subsystem: Constants.bundleID, category: "backdrops")
    static let camera = Logger(subsystem: Constants.bundleID, category: "camera")
    static let compositing = Logger(subsystem: Constants.bundleID, category: "compositing")
    static let photos = Logger(subsystem: Constants.bundleID, category: "photos")
    static let compose = Logger(subsystem: Constants.bundleID, category: "compose")
    static let guest = Logger(subsystem: Constants.bundleID, category: "guest")
}

/// An error that carries a plain-language message for the person at the iPad.
protocol UserFacingError: Error {
    var userMessage: String { get }
}
