import Foundation

/// How a backdrop's image is fitted to the strip, which is much taller and narrower than the art.
enum BackdropFit: String, Codable, Hashable, Sendable {
    /// Enlarged until it covers the strip; the sides are cropped. For all-over artwork.
    case fill
    /// Scaled to the strip's width so both side borders show. The top and bottom of the art stay
    /// as they are and the middle band repeats to reach the strip's height. For artwork that is a
    /// border around an open centre.
    case frame
}
