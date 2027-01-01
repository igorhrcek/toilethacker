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
    public let threadRails: [Color]
    public let isDark: Bool

    public init(
        background: Color,
        surface: Color,
        elevatedSurface: Color,
        primaryText: Color,
        secondaryText: Color,
        tertiaryText: Color,
        separator: Color,
        accent: Color,
        upvote: Color,
        codeBackground: Color,
        quoteBorder: Color,
        threadRails: [Color] = [],
        isDark: Bool
    ) {
        self.background = background
        self.surface = surface
        self.elevatedSurface = elevatedSurface
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.tertiaryText = tertiaryText
        self.separator = separator
        self.accent = accent
        self.upvote = upvote
        self.codeBackground = codeBackground
        self.quoteBorder = quoteBorder
        self.threadRails = threadRails
        self.isDark = isDark
    }

    public static func resolve(
        settings: AppSettings,
        systemColorScheme: ColorScheme
    ) -> ThemePalette {
        let selection = settings.resolvedThemeSelection(systemIsDark: systemColorScheme == .dark)
        let tokens = selection.isDark ? selection.theme.dark : selection.theme.light
        let usePaletteAccent = !selection.theme.usesCustomAccentByDefault && settings.useThemeAccent
        let resolvedAccent = usePaletteAccent
            ? Color(hex: tokens.accent)
            : accentColor(for: settings.accent, customHex: settings.customAccentHex)
        return resolve(
            tokens: tokens,
            accent: resolvedAccent,
            mutedContrast: settings.mutedTextContrast,
            isDark: selection.isDark
        )
    }

    public static func resolve(
        tokens: ThemeVariantTokens,
        accent: Color,
        mutedContrast: Bool = false,
        isDark: Bool
    ) -> ThemePalette {
        ThemePalette(
            background: Color(hex: tokens.background),
            surface: Color(hex: tokens.surface),
            elevatedSurface: Color(hex: tokens.elevatedSurface),
            primaryText: Color(hex: mutedContrast ? tokens.mutedPrimaryText : tokens.primaryText),
            secondaryText: Color(hex: tokens.secondaryText),
            tertiaryText: Color(hex: tokens.tertiaryText),
            separator: Color(hex: tokens.separator),
            accent: accent,
            upvote: accent,
            codeBackground: Color(hex: tokens.codeBackground),
            quoteBorder: Color(hex: tokens.quoteBorder),
            threadRails: tokens.rails.map { Color(hex: $0) },
            isDark: isDark
        )
    }

    public static func resolve(
        mode: AppSettings.ThemeMode,
        accent: AppSettings.AccentPalette,
        customAccentHex: UInt32 = 0xFF6600,
        mutedContrast: Bool = false,
        systemColorScheme: ColorScheme
    ) -> ThemePalette {
        var settings = AppSettings()
        settings.theme = mode
        settings.accent = accent
        settings.customAccentHex = customAccentHex
        settings.mutedTextContrast = mutedContrast
        return resolve(settings: settings, systemColorScheme: systemColorScheme)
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
            if !threadRails.isEmpty {
                return threadRails[(depth - 1) % threadRails.count].opacity(isDark ? 0.72 : 0.62)
            }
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

public extension AppSettings {
    var resolvedPreferredColorScheme: ColorScheme? {
        switch appearanceMode {
        case .light: return .light
        case .dark: return .dark
        case .system:
            let usesDefaultPairing = lightThemeID == ThemeCatalog.defaultLightID
                && darkThemeID == ThemeCatalog.defaultDarkID
            if usesDefaultPairing, theme != .system {
                return theme.preferredColorScheme
            }
            return nil
        }
    }
}
