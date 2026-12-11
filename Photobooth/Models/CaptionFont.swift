import UIKit

/// The typeface for a session's strip caption (title and date). Every case ships with iPadOS,
/// so nothing is bundled. The title uses the family's bold face, the date its regular face.
enum CaptionFont: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case rounded
    case avenirNext
    case futura
    case serif
    case didot
    case copperplate
    case americanTypewriter
    case markerFelt
    case noteworthy

    var id: String { rawValue }

    /// Name shown to the admin in Setup.
    var displayName: String {
        switch self {
        case .system: "Standard"
        case .rounded: "Rounded"
        case .avenirNext: "Avenir Next"
        case .futura: "Futura"
        case .serif: "Serif"
        case .didot: "Didot"
        case .copperplate: "Copperplate"
        case .americanTypewriter: "Typewriter"
        case .markerFelt: "Marker"
        case .noteworthy: "Noteworthy"
        }
    }

    /// The bold face for the title.
    func titleFont(size: CGFloat) -> UIFont {
        switch self {
        case .system: .systemFont(ofSize: size, weight: .bold)
        case .rounded: Self.designed(.rounded, size: size, weight: .bold)
        case .serif: Self.designed(.serif, size: size, weight: .bold)
        default: Self.named(faceNames.title, size: size, fallbackWeight: .bold)
        }
    }

    /// The regular face for the date.
    func dateFont(size: CGFloat) -> UIFont {
        switch self {
        case .system: .systemFont(ofSize: size, weight: .regular)
        case .rounded: Self.designed(.rounded, size: size, weight: .medium)
        case .serif: Self.designed(.serif, size: size, weight: .regular)
        default: Self.named(faceNames.date, size: size, fallbackWeight: .regular)
        }
    }

    /// PostScript names of the title and date faces for the named families.
    private var faceNames: (title: String, date: String) {
        switch self {
        case .avenirNext: ("AvenirNext-Bold", "AvenirNext-Medium")
        case .futura: ("Futura-Bold", "Futura-Medium")
        case .didot: ("Didot-Bold", "Didot")
        case .copperplate: ("Copperplate-Bold", "Copperplate")
        case .americanTypewriter: ("AmericanTypewriter-Bold", "AmericanTypewriter")
        case .markerFelt: ("MarkerFelt-Wide", "MarkerFelt-Thin")
        case .noteworthy: ("Noteworthy-Bold", "Noteworthy-Light")
        case .system, .rounded, .serif: ("", "")
        }
    }

    private static func designed(_ design: UIFontDescriptor.SystemDesign, size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(design) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    /// A missing face (never expected on iPadOS) falls back to the system font rather than failing.
    private static func named(_ name: String, size: CGFloat, fallbackWeight: UIFont.Weight) -> UIFont {
        UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: fallbackWeight)
    }
}
