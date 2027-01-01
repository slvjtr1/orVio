import SwiftUI

/// Five persistent top-level navigation destinations for orVio.
enum OrVioTab: Int, CaseIterable, Identifiable, Sendable {
    case home = 0
    case discover = 1
    case library = 2
    case calendar = 3
    case settings = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home:     return "Home"
        case .discover: return "Discover"
        case .library:  return "Library"
        case .calendar: return "Calendar"
        case .settings: return "Settings"
        }
    }

    /// Filled/prominent SF Symbol used when selected.
    var selectedIcon: String {
        switch self {
        case .home:     return "house.fill"
        case .discover: return "safari.fill"
        case .library:  return "rectangle.stack.fill"
        case .calendar: return "calendar"
        case .settings: return "slider.horizontal.3"
        }
    }

    /// Lighter outline SF Symbol used when unselected for clear visual hierarchy.
    var unselectedIcon: String {
        switch self {
        case .home:     return "house"
        case .discover: return "safari"
        case .library:  return "rectangle.stack"
        case .calendar: return "calendar"
        case .settings: return "slider.horizontal.3"
        }
    }

    func icon(isSelected: Bool) -> String {
        isSelected ? selectedIcon : unselectedIcon
    }

    var accessibilityHint: String {
        switch self {
        case .home:     return "Opens Home dashboard"
        case .discover: return "Opens Discover and Search"
        case .library:  return "Opens your local Library"
        case .calendar: return "Opens release Calendar"
        case .settings: return "Opens Settings"
        }
    }
}
