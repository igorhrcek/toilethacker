import Foundation
import Testing
@testable import HNCore

@Suite("Theme Catalog & Reading Contrast")
struct ThemeCatalogTests {
    private func relativeLuminance(_ hex: UInt32) -> Double {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    private func contrastRatio(_ a: UInt32, _ b: UInt32) -> Double {
        let l1 = relativeLuminance(a)
        let l2 = relativeLuminance(b)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    @Test func catalogContainsFourBuiltInsAndAllFiftyGalleryThemes() {
        let all = ThemeCatalog.all
        #expect(all.count == 54)
        #expect(Set(all.map(\.id)).count == 54)
        #expect(all.filter(\.isBuiltIn).count == 4)
        #expect(all.filter { !$0.isBuiltIn }.count == 50)

        let expectedIDs = [
            "default-light", "paper", "default-dark", "oled-black",
            "dracula", "catppuccin-latte", "catppuccin-macchiato", "catppuccin-mocha",
            "nord", "tokyo-night", "tokyo-night-storm", "tokyo-night-moon",
            "gruvbox-dark", "gruvbox-material", "solarized-dark", "solarized-light",
            "ros-pine", "ros-pine-moon", "ros-pine-dawn",
            "kanagawa-wave", "kanagawa-dragon", "monokai-pro", "cyberpunk-2077",
        ]
        for id in expectedIDs {
            #expect(ThemeCatalog.byID[id] != nil, "Missing expected theme id: \(id)")
        }
        for theme in all {
            #expect(!theme.name.isEmpty)
            #expect(theme.light.rails.count == 6)
            #expect(theme.dark.rails.count == 6)
        }
    }

    @Test func allThemesMeetReadingFirstWCAGContrastThresholds() {
        for theme in ThemeCatalog.all {
            for (label, tokens) in [("light", theme.light), ("dark", theme.dark)] {
                let primaryVsBg = contrastRatio(tokens.primaryText, tokens.background)
                let primaryVsSurface = contrastRatio(tokens.primaryText, tokens.surface)
                let mutedVsBg = contrastRatio(tokens.mutedPrimaryText, tokens.background)
                let secondaryVsBg = contrastRatio(tokens.secondaryText, tokens.background)
                let accentVsBg = contrastRatio(tokens.accent, tokens.background)

                #expect(
                    primaryVsBg >= 9.0,
                    "\(theme.id) \(label) primaryText vs background too low: \(primaryVsBg)"
                )
                #expect(
                    primaryVsSurface >= 8.0,
                    "\(theme.id) \(label) primaryText vs surface too low: \(primaryVsSurface)"
                )
                #expect(
                    mutedVsBg >= 7.0,
                    "\(theme.id) \(label) mutedPrimaryText vs background too low: \(mutedVsBg)"
                )
                #expect(
                    tokens.mutedPrimaryText != tokens.primaryText,
                    "\(theme.id) \(label) mutedPrimaryText must differ from primaryText"
                )
                #expect(
                    secondaryVsBg >= 4.5,
                    "\(theme.id) \(label) secondaryText vs background too low: \(secondaryVsBg)"
                )
                #expect(
                    accentVsBg >= 3.8,
                    "\(theme.id) \(label) accent vs background too low: \(accentVsBg)"
                )
            }
        }
    }
}
