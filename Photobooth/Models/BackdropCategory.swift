import Foundation

/// The kind of occasion a backdrop suits. `custom` marks photos imported by the admin.
enum BackdropCategory: String, Codable, CaseIterable, Hashable, Sendable {
    case holidays
    case birthday
    case anniversary
    case custom

    var displayName: String {
        switch self {
        case .holidays: "Holidays"
        case .birthday: "Birthday"
        case .anniversary: "Anniversary"
        case .custom: "Mine"
        }
    }
}

/// The filter chips above the backdrop grid: `All / Holidays / Birthday / Anniversary / Mine`.
enum BackdropFilter: String, CaseIterable, Hashable, Identifiable, Sendable {
    case all
    case holidays
    case birthday
    case anniversary
    case mine

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .holidays: "Holidays"
        case .birthday: "Birthday"
        case .anniversary: "Anniversary"
        case .mine: "Mine"
        }
    }

    /// Whether `backdrop` shows under this filter.
    func matches(_ backdrop: Backdrop) -> Bool {
        switch self {
        case .all: true
        case .holidays: backdrop.category == .holidays
        case .birthday: backdrop.category == .birthday
        case .anniversary: backdrop.category == .anniversary
        case .mine: backdrop.category == .custom
        }
    }
}
