import HNCore
import SwiftUI

/// Which side of the Light/Dark theme pairing is being configured.
public enum ThemePairingSlot: Sendable, Equatable {
    case light
    case dark

    var title: String {
        switch self {
        case .light: "Light Theme"
        case .dark: "Dark Theme"
        }
    }

    var isDark: Bool { self == .dark }
}

/// Visual gallery for picking any of the 54 reading-first themes (4 classics + 50 editor themes)
/// for either the Light or Dark pairing slot.
struct ThemeGalleryView: View {
    let slot: ThemePairingSlot

    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var searchText = ""
    @State private var selectedCategory: ThemeCategoryFilter = .all

    private enum ThemeCategoryFilter: String, CaseIterable, Identifiable {
        case all
        case builtIn
        case popular
        case warm
        case cool
        case vibrant

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: "All"
            case .builtIn: "Classic"
            case .popular: "Popular"
            case .warm: "Warm"
            case .cool: "Cool"
            case .vibrant: "Vibrant"
            }
        }

        func matches(_ theme: AppThemeDefinition) -> Bool {
            switch self {
            case .all: true
            case .builtIn: theme.category == .builtIn
            case .popular: theme.category == .popular
            case .warm: theme.category == .warm
            case .cool: theme.category == .cool
            case .vibrant: theme.category == .vibrant
            }
        }
    }

    private var selectedThemeID: String {
        slot == .light ? env.settings.lightThemeID : env.settings.darkThemeID
    }

    private var selectedTheme: AppThemeDefinition {
        ThemeCatalog.theme(forID: selectedThemeID, fallbackIsDark: slot.isDark)
    }

    private var activePreviewPalette: ThemePalette {
        resolvePalette(for: selectedTheme)
    }

    private var filteredThemes: [AppThemeDefinition] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ThemeCatalog.all.filter { theme in
            guard selectedCategory.matches(theme) else { return false }
            if query.isEmpty { return true }
            return theme.name.lowercased().contains(query) || theme.id.contains(query)
        }
    }

    var body: some View {
        let palette = activePreviewPalette
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                readingPreviewCard(theme: selectedTheme, palette: palette)
                categoryFilterBar(palette: palette)

                if filteredThemes.isEmpty {
                    Text("No themes match \"\(searchText)\".")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                } else {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12),
                        ],
                        spacing: 12
                    ) {
                        ForEach(filteredThemes) { theme in
                            themeCard(theme, hostPalette: palette)
                        }
                    }
                }

                Text(
                    "All 54 themes are contrast-calibrated so long threads and articles stay easy on the eyes."
                )
                .font(.system(size: 12.5))
                .foregroundStyle(palette.secondaryText)
                .padding(.horizontal, 4)
                .padding(.top, 2)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(slot.title)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .searchable(text: $searchText, prompt: "Search \(ThemeCatalog.all.count) themes...")
            .tint(palette.accent)
    }

    private func readingPreviewCard(theme: AppThemeDefinition, palette: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(theme.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text(slot == .light ? "Day" : "Night")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(palette.accent.opacity(0.16)))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Show HN: Fast, calm reading with themes calibrated for clarity")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    Text("news.ycombinator.com")
                    Text("·")
                    Text("248 pts")
                    Text("·")
                    Text("pg")
                }
                .font(.system(size: 11.5))
                .foregroundStyle(palette.secondaryText)
            }

            Rectangle()
                .fill(palette.separator)
                .frame(height: 0.5)

            VStack(alignment: .leading, spacing: 8) {
                previewCommentLine(
                    author: "dang",
                    text: "High contrast body text keeps long discussions effortless to scan.",
                    depth: 0,
                    palette: palette
                )
                previewCommentLine(
                    author: "tptacek",
                    text: "Theme-matched rails keep nesting legible without shouting.",
                    depth: 1,
                    palette: palette
                )
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.surface)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 0.75)
        }
    }

    private func previewCommentLine(
        author: String,
        text: String,
        depth: Int,
        palette: ThemePalette
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if depth > 0 {
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(palette.depthGuideColor(for: depth, style: .multiColor))
                    .frame(width: 2)
                    .padding(.vertical, 2)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(author)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(depth == 0 ? palette.accent : palette.primaryText)
                Text(text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
            }
        }
        .padding(.leading, CGFloat(depth) * 10)
    }

    private func categoryFilterBar(palette: ThemePalette) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ThemeCategoryFilter.allCases) { filter in
                    let isActive = selectedCategory == filter
                    Button {
                        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
                        withAnimation(HNMotion.adaptive(HNMotion.quick, reduceMotion: reduceMotion)) {
                            selectedCategory = filter
                        }
                    } label: {
                        Text(filter.title)
                            .font(.system(size: 13.5, weight: isActive ? .semibold : .medium))
                            .foregroundStyle(isActive ? Color.white : palette.secondaryText)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(
                                Capsule().fill(isActive ? palette.accent : palette.surface)
                            )
                            .overlay {
                                if !isActive {
                                    Capsule().strokeBorder(palette.separator, lineWidth: 0.75)
                                }
                            }
                    }
                    .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func themeCard(_ theme: AppThemeDefinition, hostPalette: ThemePalette) -> some View {
        let tokens = slot.isDark ? theme.dark : theme.light
        let cardPalette = resolvePalette(for: theme)
        let isSelected = selectedThemeID == theme.id

        return Button {
            selectTheme(theme)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                // Miniature HN screen swatch
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        Capsule()
                            .fill(cardPalette.accent)
                            .frame(width: 24, height: 5)
                        Spacer()
                        Circle()
                            .fill(cardPalette.tertiaryText)
                            .frame(width: 5, height: 5)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(cardPalette.primaryText)
                            .frame(height: 5)
                            .frame(maxWidth: .infinity)
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(cardPalette.secondaryText)
                            .frame(width: 68, height: 4)
                    }
                    .padding(7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(cardPalette.surface)
                    )

                    HStack(spacing: 5) {
                        ForEach(0 ..< min(4, tokens.rails.count), id: \.self) { idx in
                            RoundedRectangle(cornerRadius: 1, style: .continuous)
                                .fill(Color(hex: tokens.rails[idx]))
                                .frame(width: 3, height: 12)
                        }
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(cardPalette.secondaryText.opacity(0.6))
                            .frame(height: 4)
                    }
                    .padding(.horizontal, 4)
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(cardPalette.background)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(cardPalette.separator, lineWidth: 0.75)
                }

                HStack(spacing: 6) {
                    Text(theme.name)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(hostPalette.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 2)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(hostPalette.accent)
                    }
                }
                .padding(.horizontal, 2)
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(hostPalette.surface)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isSelected ? hostPalette.accent : hostPalette.separator,
                        lineWidth: isSelected ? 2 : 0.75
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.97))
        .accessibilityIdentifier("theme-card-\(theme.id)")
        .accessibilityLabel(theme.name)
        .accessibilityValue(isSelected ? "Selected" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func resolvePalette(for theme: AppThemeDefinition) -> ThemePalette {
        let tokens = slot.isDark ? theme.dark : theme.light
        let usePaletteAccent = !theme.usesCustomAccentByDefault && env.settings.useThemeAccent
        let resolvedAccent = usePaletteAccent
            ? Color(hex: tokens.accent)
            : ThemePalette.accentColor(for: env.settings.accent, customHex: env.settings.customAccentHex)
        return ThemePalette.resolve(
            tokens: tokens,
            accent: resolvedAccent,
            mutedContrast: env.settings.mutedTextContrast,
            isDark: slot.isDark
        )
    }

    private func selectTheme(_ theme: AppThemeDefinition) {
        guard selectedThemeID != theme.id else { return }
        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
        withAnimation(HNMotion.adaptive(HNMotion.quick, reduceMotion: reduceMotion)) {
            if slot == .light {
                env.settings.lightThemeID = theme.id
            } else {
                env.settings.darkThemeID = theme.id
            }
            if !theme.usesCustomAccentByDefault {
                env.settings.useThemeAccent = true
            }
        }
    }
}

/// Compact 3-color preview pill used inside Appearance settings rows.
struct ThemeSwatchPill: View {
    let theme: AppThemeDefinition
    let isDark: Bool

    var body: some View {
        let tokens = isDark ? theme.dark : theme.light
        HStack(spacing: -4) {
            Circle()
                .fill(Color(hex: tokens.background))
                .frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(Color(hex: tokens.separator), lineWidth: 0.75))
            Circle()
                .fill(Color(hex: tokens.surface))
                .frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(Color(hex: tokens.separator), lineWidth: 0.75))
            Circle()
                .fill(Color(hex: tokens.accent))
                .frame(width: 14, height: 14)
        }
    }
}
