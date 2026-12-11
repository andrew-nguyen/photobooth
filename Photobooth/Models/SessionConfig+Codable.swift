import Foundation

/// Hand-written so sessions saved before background sets and caption fonts existed still load:
/// an old file's single `backdropID` becomes a set of one, and a missing or unknown font is the
/// standard one. `backdropID` is still written, so the file stays readable either way.
extension SessionConfig: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, eventName, eventDate, albumName, photoCount, countdownSeconds
        case backdropID, backdropIDs, captionFont, createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let ids = try container.decodeIfPresent([String].self, forKey: .backdropIDs)
        let legacyID = try container.decodeIfPresent(String.self, forKey: .backdropID)
        guard let backdropIDs = ids ?? legacyID.map({ [$0] }) else {
            throw DecodingError.keyNotFound(CodingKeys.backdropIDs, .init(
                codingPath: container.codingPath, debugDescription: "No strip background in saved session"))
        }
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            eventName: try container.decode(String.self, forKey: .eventName),
            eventDate: try container.decode(Date.self, forKey: .eventDate),
            albumName: try container.decode(String.self, forKey: .albumName),
            photoCount: try container.decode(Int.self, forKey: .photoCount),
            countdownSeconds: try container.decode(Int.self, forKey: .countdownSeconds),
            backdropIDs: backdropIDs,
            captionFont: (try? container.decodeIfPresent(CaptionFont.self, forKey: .captionFont)) ?? .system,
            createdAt: try container.decode(Date.self, forKey: .createdAt))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(eventName, forKey: .eventName)
        try container.encode(eventDate, forKey: .eventDate)
        try container.encode(albumName, forKey: .albumName)
        try container.encode(photoCount, forKey: .photoCount)
        try container.encode(countdownSeconds, forKey: .countdownSeconds)
        try container.encode(backdropID, forKey: .backdropID)
        try container.encode(backdropIDs, forKey: .backdropIDs)
        try container.encode(captionFont, forKey: .captionFont)
        try container.encode(createdAt, forKey: .createdAt)
    }
}
