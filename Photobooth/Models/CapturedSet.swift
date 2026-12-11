import UIKit

/// One guest turn's result: the individual composited photos plus the strip.
struct CapturedSet: Identifiable, Equatable {
    let id: UUID
    /// Composited, mirrored (selfie view) 3:4 portrait photos in shot order.
    let photos: [UIImage]
    /// The vertical strip made from `photos`.
    let strip: UIImage
    /// The strip as JPEG for the compose sheet, encoded off the main actor when the set is built.
    /// `nil` if encoding failed (Send then explains and offers Skip).
    let stripJPEG: Data?
    let createdAt: Date

    init(id: UUID = UUID(), photos: [UIImage], strip: UIImage, stripJPEG: Data? = nil, createdAt: Date = Date()) {
        self.id = id
        self.photos = photos
        self.strip = strip
        self.stripJPEG = stripJPEG
        self.createdAt = createdAt
    }

    static func == (lhs: CapturedSet, rhs: CapturedSet) -> Bool {
        lhs.id == rhs.id
    }
}
