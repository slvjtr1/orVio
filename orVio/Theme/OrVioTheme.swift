import SwiftUI
import Observation

/// 8 curated orVio theme presets. Crimson is the default brand identity.
enum OrVioThemePreset: String, CaseIterable, Identifiable, Sendable {
    case crimson
    case burgundy
    case ruby
    case purple
    case sapphire
    case emerald
    case amber
    case monochrome

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .crimson:    return "Crimson"
        case .burgundy:   return "Burgundy"
        case .ruby:       return "Ruby"
        case .purple:     return "Purple"
        case .sapphire:   return "Sapphire"
        case .emerald:    return "Emerald"
        case .amber:      return "Amber"
        case .monochrome: return "Monochrome"
        }
    }

    var accentHex: UInt32 {
        switch self {
        case .crimson:    return 0xA61939
        case .burgundy:   return 0x681329
        case .ruby:       return 0xC81D4E
        case .purple:     return 0x8C5CFF
        case .sapphire:   return 0x2563EB
        case .emerald:    return 0x10B981
        case .amber:      return 0xF59E0B
        case .monochrome: return 0xF7F3F4
        }
    }

    var highlightHex: UInt32 {
        switch self {
        case .crimson:    return 0xD83A59
        case .burgundy:   return 0xA61939
        case .ruby:       return 0xEF4F74
        case .purple:     return 0xB794FF
        case .sapphire:   return 0x60A5FA
        case .emerald:    return 0x6EE7B7
        case .amber:      return 0xFCD34D
        case .monochrome: return 0xAFA3A8
        }
    }

    var deepHex: UInt32 {
        switch self {
        case .crimson:    return 0x390B1C
        case .burgundy:   return 0x260612
        case .ruby:       return 0x4C0A1E
        case .purple:     return 0x2D1B5E
        case .sapphire:   return 0x0F265A
        case .emerald:    return 0x064231
        case .amber:      return 0x5C3304
        case .monochrome: return 0x1C191B
        }
    }

    var accent: Color { Color(hex: accentHex) }
    var highlight: Color { Color(hex: highlightHex) }
    var deep: Color { Color(hex: deepHex) }

    /// Subtle shell tint tuned so native iOS 26 Liquid Glass refraction remains transparent and alive.
    var glassTint: Color {
        switch self {
        case .monochrome: return Color.white.opacity(0.04)
        default:          return deep.opacity(0.14)
        }
    }

    /// Luminous controlled tint for the single active morphing glass selection lens.
    var activeGlassTint: Color {
        switch self {
        case .monochrome: return Color.white.opacity(0.18)
        default:          return accent.opacity(0.24)
        }
    }

    var onAccent: Color {
        switch self {
        case .monochrome, .amber: return Color(hex: 0x050506)
        default:                  return Color(hex: 0xF7F3F4)
        }
    }
}

enum OrVioSpacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let screen: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
    static let dockClearance: CGFloat = 112
}

enum OrVioRadius {
    static let sm: CGFloat = 8
    static let card: CGFloat = 14
    static let hero: CGFloat = 22
    static let sheet: CGFloat = 20
}

enum OrVioPalette {
    static let background         = Color(hex: 0x050506)
    static let elevatedBackground = Color(hex: 0x0D090C)
    static let surface            = Color(hex: 0x160F13)
    static let secondarySurface   = Color(hex: 0x24131B)
    static let deepBurgundy       = Color(hex: 0x390B1C)
    static let burgundy           = Color(hex: 0x681329)
    static let crimson            = Color(hex: 0xA61939)
    static let highlightCrimson   = Color(hex: 0xE03E60)
    static let primaryText        = Color(hex: 0xF9F5F6)
    static let secondaryText      = Color(hex: 0xB8AAB0)

    /// Subtle cinematic obsidian-to-burgundy ambient glow placed behind top-level screens.
    static func ambientBackdrop(accent: Color) -> some View {
        ZStack {
            background
            RadialGradient(
                colors: [accent.opacity(0.22), Color.clear],
                center: .top,
                startRadius: 10,
                endRadius: 420
            )
            RadialGradient(
                colors: [deepBurgundy.opacity(0.32), Color.clear],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 360
            )
        }
        .ignoresSafeArea()
    }
}

@MainActor
@Observable
final class OrVioThemeManager {
    private static let key = "orvio.theme.preset"

    var preset: OrVioThemePreset {
        didSet { UserDefaults.standard.set(preset.rawValue, forKey: Self.key) }
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.key)
        self.preset = saved.flatMap(OrVioThemePreset.init(rawValue:)) ?? .crimson
    }

    var accentGradient: LinearGradient {
        LinearGradient(
            colors: [preset.deep, preset.accent, preset.highlight],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: opacity
        )
    }
}
