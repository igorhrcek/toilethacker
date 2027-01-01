import HNCore
import SwiftUI

/// Resolved color tokens for the active theme, accent, contrast preference, and color scheme.
public struct ThemePalette: Sendable, Equatable {
    public let background: Color
    public let surface: Color
    public let elevatedSurface: Color
    public let primaryText: Color
    public let secondaryText: Color
    public let tertiaryText: Color
    public let separator: Color
    public let accent: Color
    public let upvote: Color
    public let codeBackground: Color
    public let quoteBorder: Color
    public let isDark: Bool

    public static func resolve(
        settings: AppSettings,
        systemColorScheme: ColorScheme
    ) -> ThemePalette {
        resolve(
            mode: settings.theme,
            accent: settings.accent,
            customAccentHex: settings.customAccentHex,
            mutedContrast: settings.mutedTextContrast,
            systemColorScheme: systemColorScheme
        )
    }

    public static func resolve(
        mode: AppSettings.ThemeMode,
        accent: AppSettings.AccentPalette,
        customAccentHex: UInt32 = 0xFF6600,
        mutedContrast: Bool = false,
        systemColorScheme: ColorScheme
    ) -> ThemePalette {
        let accentColor = accentColor(for: accent, customHex: customAccentHex)
        let effectiveDark: Bool = switch mode {
        case .system: systemColorScheme == .dark
        case .light, .paper: false
        case .dark, .oledBlack: true
        }

        switch mode {
        case .paper:
            return ThemePalette(
                background: Color(hex: 0xFAF6EE),
                surface: Color(hex: 0xF2ECE0),
                elevatedSurface: Color(hex: 0xEFE7D8),
                primaryText: mutedContrast ? Color(hex: 0x453E36) : Color(hex: 0x241F1A),
                secondaryText: Color(hex: 0x6F6558),
                tertiaryText: Color(hex: 0x9B9082),
                separator: Color(hex: 0xE5DCCB),
                accent: accentColor,
                upvote: accentColor,
                codeBackground: Color(hex: 0xEDE5D5),
                quoteBorder: Color(hex: 0xCBBFA9),
                isDark: false
            )
        case .oledBlack:
            return ThemePalette(
                background: Color.black,
                surface: Color(hex: 0x101114),
                elevatedSurface: Color(hex: 0x181A1F),
                primaryText: mutedContrast ? Color(hex: 0xC8CBD2) : Color(hex: 0xF5F5F7),
                secondaryText: Color(hex: 0x989BA5),
                tertiaryText: Color(hex: 0x666A75),
                separator: Color(hex: 0x22252C),
                accent: accentColor,
                upvote: accentColor,
                codeBackground: Color(hex: 0x14161B),
                quoteBorder: Color(hex: 0x353944),
                isDark: true
            )
        case .dark,
             .system where effectiveDark:
            return ThemePalette(
                background: Color(hex: 0x121316),
                surface: Color(hex: 0x1B1D22),
                elevatedSurface: Color(hex: 0x23262D),
                primaryText: mutedContrast ? Color(hex: 0xC9CCD4) : Color(hex: 0xF2F3F5),
                secondaryText: Color(hex: 0x9A9EA8),
                tertiaryText: Color(hex: 0x696D78),
                separator: Color(hex: 0x282B33),
                accent: accentColor,
                upvote: accentColor,
                codeBackground: Color(hex: 0x1E2027),
                quoteBorder: Color(hex: 0x3C414E),
                isDark: true
            )
        default:
            return ThemePalette(
                background: Color(hex: 0xFFFFFF),
                surface: Color(hex: 0xF6F6F8),
                elevatedSurface: Color(hex: 0xEFEFF2),
                primaryText: mutedContrast ? Color(hex: 0x3A3C42) : Color(hex: 0x141416),
                secondaryText: Color(hex: 0x64666F),
                tertiaryText: Color(hex: 0x9A9CA6),
                separator: Color(hex: 0xE9E9EE),
                accent: accentColor,
                upvote: accentColor,
                codeBackground: Color(hex: 0xF2F3F5),
                quoteBorder: Color(hex: 0xD2D4DC),
                isDark: false
            )
        }
    }

    public static func accentColor(
        for palette: AppSettings.AccentPalette,
        customHex: UInt32 = 0xFF6600
    ) -> Color {
        switch palette {
        case .hnOrange: Color(hex: 0xFF6600)
        case .cobalt: Color(hex: 0x2563EB)
        case .emerald: Color(hex: 0x10B981)
        case .coral: Color(hex: 0xF43F5E)
        case .indigo: Color(hex: 0x6366F1)
        case .graphite: Color(hex: 0x52525B)
        case .custom: Color(hex: customHex)
        }
    }

    /// Subtle, calm vertical thread guide colors honoring the user's `ThreadRailStyle`.
    public func depthGuideColor(for depth: Int, style: AppSettings.ThreadRailStyle) -> Color {
        guard depth > 0 else { return .clear }
        switch style {
        case .off:
            return .clear
        case .subtleGray:
            return separator.opacity(isDark ? 1.0 : 0.95)
        case .accent:
            return accent.opacity(isDark ? 0.6 : 0.5)
        case .multiColor:
            let rails: [Color] = isDark
                ? [
                    Color(hex: 0xFF7A2F).opacity(0.65),
                    Color(hex: 0x3B82F6).opacity(0.65),
                    Color(hex: 0x10B981).opacity(0.65),
                    Color(hex: 0xA855F7).opacity(0.65),
                    Color(hex: 0xF59E0B).opacity(0.65),
                    Color(hex: 0xEC4899).opacity(0.65),
                ]
                : [
                    Color(hex: 0xEA580C).opacity(0.55),
                    Color(hex: 0x2563EB).opacity(0.55),
                    Color(hex: 0x059669).opacity(0.55),
                    Color(hex: 0x7C3AED).opacity(0.55),
                    Color(hex: 0xD97706).opacity(0.55),
                    Color(hex: 0xDB2777).opacity(0.55),
                ]
            return rails[(depth - 1) % rails.count]
        }
    }
}

/// Typography and spacing helpers derived from `AppSettings`.
public struct ThemeTypography: Sendable {
    public let design: Font.Design
    public let headlineWeight: Font.Weight
    public let baseOffset: CGFloat
    public let headlineOffset: CGFloat
    public let commentOffset: CGFloat
    public let lineSpacing: CGFloat
    public let rowVerticalPadding: CGFloat
    public let commentVerticalPadding: CGFloat
    public let commentIndentStep: CGFloat

    public init(settings: AppSettings) {
        design = switch settings.font {
        case .system: .default
        case .serif: .serif
        case .rounded: .rounded
        case .mono: .monospaced
        }
        headlineWeight = switch settings.headlineWeight {
        case .regular: .regular
        case .semibold: .semibold
        case .bold: .bold
        }
        baseOffset = CGFloat(settings.textSizeOffset)
        headlineOffset = CGFloat(settings.headlineSizeOffset)
        commentOffset = CGFloat(settings.commentSizeOffset)
        lineSpacing = CGFloat(max(0, min(10, settings.lineSpacingPoints)))
        rowVerticalPadding = CGFloat(max(4, min(24, settings.rowPaddingPoints)))
        commentVerticalPadding = CGFloat(max(4, min(24, settings.rowPaddingPoints - 1)))
        commentIndentStep = CGFloat(max(4, min(20, settings.commentIndentPoints)))
    }

    public var storyTitle: Font {
        .system(size: max(12.5, 16.5 + baseOffset + headlineOffset), weight: headlineWeight, design: design)
    }

    public var storyHeaderTitle: Font {
        .system(size: max(16, 20 + baseOffset + headlineOffset), weight: .bold, design: design)
    }

    public var commentBody: Font {
        .system(size: max(12, 15 + baseOffset + commentOffset), weight: .regular, design: design)
    }

    public var codeBody: Font {
        .system(size: max(11, 13.5 + baseOffset + commentOffset * 0.7), weight: .regular, design: .monospaced)
    }

    public var metadata: Font {
        .system(size: max(10.5, 12.5 + baseOffset * 0.5), weight: .regular, design: .default)
    }

    public var metadataBold: Font {
        .system(size: max(10.5, 12.5 + baseOffset * 0.5), weight: .semibold, design: .default)
    }
}

public extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }

    /// Converts a SwiftUI `Color` to an RGB `UInt32` hex value for persistence.
    func toHexRGB() -> UInt32? {
        #if os(iOS)
            var r: CGFloat = 0
            var g: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 0
            guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        #elseif os(macOS)
            guard let converted = NSColor(self).usingColorSpace(.sRGB) else { return nil }
            let r = converted.redComponent
            let g = converted.greenComponent
            let b = converted.blueComponent
        #endif
        let ri = UInt32(max(0, min(255, Int((r * 255.0).rounded()))))
        let gi = UInt32(max(0, min(255, Int((g * 255.0).rounded()))))
        let bi = UInt32(max(0, min(255, Int((b * 255.0).rounded()))))
        return (ri << 16) | (gi << 8) | bi
    }
}

public extension AppSettings.ThemeMode {
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light, .paper: .light
        case .dark, .oledBlack: .dark
        }
    }
}
