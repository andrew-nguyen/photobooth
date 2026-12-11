import UIKit

/// One background a guest can pick: a small rendering of their strip on it.
struct StripOption: Identifiable {
    let backdropID: String
    /// The strip on this background at preview scale.
    let preview: UIImage

    var id: String { backdropID }
}

/// A finished set of photos waiting for the guest to pick a strip. The photos are already saved;
/// the full-size strip is made and saved once a background is chosen (or the default when the
/// guest retakes or walks away).
struct StripChoices: Identifiable, Equatable {
    let id: UUID
    let photos: [UIImage]
    /// One per session background, in the admin's order. The first is the default.
    let options: [StripOption]
    /// The session the photos were taken for, so a later session change can't alter this strip.
    let session: SessionConfig
    let createdAt: Date

    init(id: UUID = UUID(), photos: [UIImage], options: [StripOption], session: SessionConfig, createdAt: Date = Date()) {
        self.id = id
        self.photos = photos
        self.options = options
        self.session = session
        self.createdAt = createdAt
    }

    static func == (lhs: StripChoices, rhs: StripChoices) -> Bool {
        lhs.id == rhs.id
    }
}
