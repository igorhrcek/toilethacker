import Foundation

/// Clean, opinionated settings model delivering deep power-user customization without clutter.
/// Organized into 4 focused groups: Appearance, Reading & Navigation, Focus & Filters, and Data.
public struct AppSettings: Codable, Sendable, Equatable {

    // MARK: - 1. Appearance

    public enum AppIconChoice: String, CaseIterable, Codable, Sendable, Identifiable {
        case codeRoll
        case darkRoll
        case stallHacker
        case porcelainThrone
        case theThinker
        case cyberThrone
        case tileTerminal
        case occupiedStall
        case classicY

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .codeRoll: "Code Roll"
            case .darkRoll: "Dark Roll"
            case .stallHacker: "Stall Hacker"
            case .porcelainThrone: "Throne"
            case .theThinker: "The Thinker"
            case .cyberThrone: "Cyber Throne"
            case .tileTerminal: "Tile Terminal"
            case .occupiedStall: "Occupied Stall"
            case .classicY: "Classic Y"
            }
        }

        /// `nil` selects the primary `AppIcon` asset catalog icon.
        public var alternateIconName: String? {
            switch self {
            case .codeRoll: nil
            case .darkRoll: "AppIconDarkRoll"
            case .stallHacker: "AppIconStallHacker"
            case .porcelainThrone: "AppIconPorcelainThrone"
            case .theThinker: "AppIconTheThinker"
            case .cyberThrone: "AppIconCyberThrone"
            case .tileTerminal: "AppIconTileTerminal"
            case .occupiedStall: "AppIconOccupiedStall"
            case .classicY: "AppIconClassicY"
            }
        }

        public static func from(systemAlternateIconName name: String?) -> AppIconChoice {
            guard let name, name != "AppIconCodeRoll" else { return .codeRoll }
            return allCases.first { $0.alternateIconName == name } ?? .codeRoll
        }

        public var previewAssetName: String {
            switch self {
            case .codeRoll: "IconPreviewCodeRoll"
            case .darkRoll: "IconPreviewDarkRoll"
            case .stallHacker: "IconPreviewStallHacker"
            case .porcelainThrone: "IconPreviewPorcelainThrone"
            case .theThinker: "IconPreviewTheThinker"
            case .cyberThrone: "IconPreviewCyberThrone"
            case .tileTerminal: "IconPreviewTileTerminal"
            case .occupiedStall: "IconPreviewOccupiedStall"
            case .classicY: "IconPreviewClassicY"
            }
        }
    }

    public enum AppearanceMode: String, CaseIterable, Codable, Sendable, Identifiable {
        case system
        case light
        case dark

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .system: "Auto"
            case .light: "Light"
            case .dark: "Dark"
            }
        }
    }

    public enum ThemeMode: String, CaseIterable, Codable, Sendable, Identifiable {
        case system
        case light
        case paper
        case dark
        case oledBlack

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .system: "System"
            case .light: "Light"
            case .paper: "Paper"
            case .dark: "Dark"
            case .oledBlack: "OLED Black"
            }
        }
    }

    public enum AccentPalette: String, CaseIterable, Codable, Sendable, Identifiable {
        case hnOrange
        case cobalt
        case emerald
        case coral
        case indigo
        case graphite
        case custom

        public var id: String { rawValue }

        public static let presetCases: [AccentPalette] = [
            .hnOrange, .cobalt, .emerald, .coral, .indigo, .graphite,
        ]

        public var title: String {
            switch self {
            case .hnOrange: "HN Orange"
            case .cobalt: "Cobalt"
            case .emerald: "Emerald"
            case .coral: "Coral"
            case .indigo: "Indigo"
            case .graphite: "Graphite"
            case .custom: "Custom"
            }
        }
    }

    public enum FontChoice: String, CaseIterable, Codable, Sendable, Identifiable {
        case system
        case serif
        case rounded
        case mono

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .system: "San Francisco"
            case .serif: "New York"
            case .rounded: "Rounded"
            case .mono: "Monospace"
            }
        }
    }

    public enum HeadlineWeight: String, CaseIterable, Codable, Sendable, Identifiable {
        case regular
        case semibold
        case bold

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .regular: "Regular"
            case .semibold: "Semibold"
            case .bold: "Bold"
            }
        }
    }

    public enum RowDensity: String, CaseIterable, Codable, Sendable, Identifiable {
        case compact
        case comfortable
        case spacious

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .compact: "Compact"
            case .comfortable: "Balanced"
            case .spacious: "Spacious"
            }
        }
    }

    public enum LineSpacingPreset: String, CaseIterable, Codable, Sendable, Identifiable {
        case tight
        case balanced
        case airy

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .tight: "Tight"
            case .balanced: "Balanced"
            case .airy: "Airy"
            }
        }
    }

    public enum CommentIndentPreset: String, CaseIterable, Codable, Sendable, Identifiable {
        case tight
        case standard
        case wide

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .tight: "Tight"
            case .standard: "Standard"
            case .wide: "Wide"
            }
        }

        public var pointsPerLevel: Double {
            switch self {
            case .tight: 12
            case .standard: 16
            case .wide: 20
            }
        }
    }

    public enum StoryLayoutStyle: String, CaseIterable, Codable, Sendable, Identifiable {
        case compact
        case standard
        case full

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .compact: "Compact"
            case .standard: "Standard"
            case .full: "Full"
            }
        }

        public var summary: String {
            switch self {
            case .compact: "Minimal headlines and key counts only, without preview images."
            case .standard: "Full story metadata in the feed, with featured images inside discussions."
            case .full: "Full metadata plus featured article preview images in both the feed and discussions."
            }
        }
    }

    public enum SiteIconStyle: String, CaseIterable, Codable, Sendable, Identifiable {
        case off
        case small
        case large

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .off: "Hidden"
            case .small: "Small"
            case .large: "Large"
            }
        }
    }

    public enum SiteIconColorMode: String, CaseIterable, Codable, Sendable, Identifiable {
        case fullColor
        case monochrome

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .fullColor: "Full Color"
            case .monochrome: "Monochrome"
            }
        }
    }

    public enum ThreadRailStyle: String, CaseIterable, Codable, Sendable, Identifiable {
        case multiColor
        case accent
        case subtleGray
        case off

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .multiColor: "Multi-Color"
            case .accent: "Accent Color"
            case .subtleGray: "Subtle Gray"
            case .off: "Off"
            }
        }
    }

    // MARK: - 2. Reading & Navigation

    public enum LinkOpenMode: String, CaseIterable, Codable, Sendable, Identifiable {
        case inAppSafari
        case inAppReader
        case externalBrowser

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .inAppSafari: "In-App Safari"
            case .inAppReader: "Safari Reader"
            case .externalBrowser: "External Browser"
            }
        }
    }

    public enum RowTapBehavior: String, CaseIterable, Codable, Sendable, Identifiable {
        case openArticle
        case openComments

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .openArticle: "Open Article"
            case .openComments: "Open Discussion"
            }
        }
    }

    public enum NewCommentHighlightStyle: String, CaseIterable, Codable, Sendable, Identifiable {
        case tinted
        case badgeOnly
        case off

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .tinted: "Tinted + Badge"
            case .badgeOnly: "Badge Only"
            case .off: "Off"
            }
        }
    }

    public enum CommentDepthLimit: Int, CaseIterable, Codable, Sendable, Identifiable {
        case all = 0
        case level1 = 1
        case level2 = 2
        case level3 = 3
        case level4 = 4
        case level5 = 5

        public var id: Int { rawValue }

        public var title: String {
            switch self {
            case .all: "Show All"
            case .level1: "Top-Level Only (1)"
            case .level2: "2 Levels"
            case .level3: "3 Levels"
            case .level4: "4 Levels"
            case .level5: "5 Levels"
            }
        }

        /// Maximum 0-indexed comment depth expanded by default (`nil` = unlimited).
        public var maxVisibleDepth: Int? {
            rawValue == 0 ? nil : rawValue - 1
        }
    }

    public enum CollapseBehavior: String, CaseIterable, Codable, Sendable, Identifiable {
        case tap
        case swipeOnly
        case off

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .tap: "Tap Comment"
            case .swipeOnly: "Swipe Only"
            case .off: "Disabled"
            }
        }
    }

    public enum HapticLevel: String, CaseIterable, Codable, Sendable, Identifiable {
        case full
        case subtle
        case off

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .full: "Full"
            case .subtle: "Subtle"
            case .off: "Off"
            }
        }
    }

    public enum StorySwipeAction: String, CaseIterable, Codable, Sendable, Identifiable {
        case upvote
        case bookmark
        case openComments
        case hide
        case share
        case none

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .upvote: "Upvote"
            case .bookmark: "Save"
            case .openComments: "Comments"
            case .hide: "Hide"
            case .share: "Share"
            case .none: "Off"
            }
        }

        public var systemImage: String {
            switch self {
            case .upvote: "arrow.up"
            case .bookmark: "bookmark"
            case .openComments: "bubble.right"
            case .hide: "eye.slash"
            case .share: "square.and.arrow.up"
            case .none: "nosign"
            }
        }
    }

    public enum PrefetchPolicy: String, CaseIterable, Codable, Sendable, Identifiable {
        case always
        case wifiOnly
        case off

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .always: "Always"
            case .wifiOnly: "Wi-Fi Only"
            case .off: "Off"
            }
        }
    }

    // MARK: - Stored Properties

    // Appearance
    public var appIcon: AppIconChoice = .codeRoll
    public var appearanceMode: AppearanceMode = .system
    public var lightThemeID: String = ThemeCatalog.defaultLightID
    public var darkThemeID: String = ThemeCatalog.defaultDarkID
    public var useThemeAccent: Bool = true
    public var theme: ThemeMode = .system
    public var mutedTextContrast: Bool = false
    public var accent: AccentPalette = .hnOrange
    public var customAccentHex: UInt32 = 0xFF6600
    public var tintMetadataAccent: Bool = false
    public var font: FontChoice = .system
    public var headlineWeight: HeadlineWeight = .semibold
    public var textSizeOffset: Double = 0 // -2 ... +4 pt global base offset
    public var headlineSizeOffset: Double = 0 // -2 ... +4 pt headline adjustment
    public var commentSizeOffset: Double = 0 // -2 ... +4 pt comment body adjustment
    public var rowPaddingPoints: Double = 12 // 4 ... 24 pt vertical padding
    public var lineSpacingPoints: Double = 3 // 0 ... 10 pt line spacing
    public var commentIndentPoints: Double = 6 // 4 ... 20 pt per nesting level
    public var lineSpacingPreset: LineSpacingPreset = .balanced
    public var density: RowDensity = .comfortable
    public var commentIndentPreset: CommentIndentPreset = .standard
    public var storyLayoutStyle: StoryLayoutStyle = .standard
    public var siteIconStyle: SiteIconStyle = .small
    public var siteIconColorMode: SiteIconColorMode = .fullColor
    public var threadRailStyle: ThreadRailStyle = .multiColor
    public var showRankNumbers: Bool = false
    public var hideScrollIndicators: Bool = false

    // Reading & Navigation
    public var defaultFeed: HNFeed = .top
    public var linkOpenMode: LinkOpenMode = .inAppSafari
    public var collapseBrowserBarOnScroll: Bool = true
    public var openYouTubeExternally: Bool = true
    public var openHNLinksInApp: Bool = true
    public var rowTapBehavior: RowTapBehavior = .openArticle
    public var cleanStoryPrefixes: Bool = false
    public var trackVisitedStories: Bool = true
    public var keepScreenAwake: Bool = false
    public var collapseBehavior: CollapseBehavior = .tap
    public var defaultCommentDepthLimit: CommentDepthLimit = .all
    public var showJumpToNextRoot: Bool = true
    public var showToolbarSearchIcon: Bool = true
    public var newCommentHighlightStyle: NewCommentHighlightStyle = .tinted
    public var dimFlaggedComments: Bool = true
    public var comfortableReadingWidth: Bool = true
    public var hapticLevel: HapticLevel = .full
    public var storyLeadingSwipe: StorySwipeAction = .upvote
    public var storyTrailingSwipe: StorySwipeAction = .bookmark

    // Focus & Filters
    public var blockAIPosts: Bool = false
    public var hideReadPosts: Bool = false
    public var disableInfiniteScroll: Bool = false
    public var stripTrackingParameters: Bool = true
    public var mutedKeywords: [String] = []
    public var mutedDomains: [String] = []
    public var mutedUsers: [String] = []

    /// Data & Storage
    public var prefetchPolicy: PrefetchPolicy = .wifiOnly
    public var syncSettingsToiCloud: Bool = true

    // Convenience computed flags
    public var showFavicons: Bool { siteIconStyle != .off }
    public var showThreadDepthColors: Bool { threadRailStyle != .off }
    public var hapticsEnabled: Bool { hapticLevel != .off }
    public var subtleHapticsOnly: Bool { hapticLevel == .subtle }
    public var tapCommentToCollapse: Bool { collapseBehavior == .tap }

    /// Resolves the active `AppThemeDefinition` and effective Light/Dark polarity.
    /// Honors legacy callers that mutate `theme` directly while preferring the new
    /// `appearanceMode` + `lightThemeID` / `darkThemeID` pairing.
    public func resolvedThemeSelection(systemIsDark: Bool) -> (theme: AppThemeDefinition, isDark: Bool) {
        let usesDefaultPairing = appearanceMode == .system
            && lightThemeID == ThemeCatalog.defaultLightID
            && darkThemeID == ThemeCatalog.defaultDarkID
        if usesDefaultPairing, theme != .system {
            switch theme {
            case .light:
                return (ThemeCatalog.theme(forID: "default-light", fallbackIsDark: false), false)
            case .paper:
                return (ThemeCatalog.theme(forID: "paper", fallbackIsDark: false), false)
            case .dark:
                return (ThemeCatalog.theme(forID: "default-dark", fallbackIsDark: true), true)
            case .oledBlack:
                return (ThemeCatalog.theme(forID: "oled-black", fallbackIsDark: true), true)
            case .system:
                break
            }
        }

        let isDark: Bool = switch appearanceMode {
        case .system: systemIsDark
        case .light: false
        case .dark: true
        }
        let targetID = isDark ? darkThemeID : lightThemeID
        return (ThemeCatalog.theme(forID: targetID, fallbackIsDark: isDark), isDark)
    }

    public init() {}

    /// Backward-compatible decoding so previously persisted settings never break when new options are added.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appIcon = try c.decodeIfPresent(AppIconChoice.self, forKey: .appIcon) ?? .codeRoll
        theme = try c.decodeIfPresent(ThemeMode.self, forKey: .theme) ?? .system
        if let decodedMode = try c.decodeIfPresent(AppearanceMode.self, forKey: .appearanceMode) {
            appearanceMode = decodedMode
            lightThemeID = try c.decodeIfPresent(String.self, forKey: .lightThemeID)
                ?? ThemeCatalog.defaultLightID
            darkThemeID = try c.decodeIfPresent(String.self, forKey: .darkThemeID)
                ?? ThemeCatalog.defaultDarkID
            useThemeAccent = try c.decodeIfPresent(Bool.self, forKey: .useThemeAccent) ?? true
        } else {
            // Migrate legacy single `theme` field cleanly to separate Light/Dark pairing.
            switch theme {
            case .system:
                appearanceMode = .system
                lightThemeID = ThemeCatalog.defaultLightID
                darkThemeID = ThemeCatalog.defaultDarkID
            case .light:
                appearanceMode = .light
                lightThemeID = "default-light"
                darkThemeID = ThemeCatalog.defaultDarkID
            case .paper:
                appearanceMode = .light
                lightThemeID = "paper"
                darkThemeID = ThemeCatalog.defaultDarkID
            case .dark:
                appearanceMode = .dark
                lightThemeID = ThemeCatalog.defaultLightID
                darkThemeID = "default-dark"
            case .oledBlack:
                appearanceMode = .dark
                lightThemeID = ThemeCatalog.defaultLightID
                darkThemeID = "oled-black"
            }
            useThemeAccent = true
        }
        mutedTextContrast = try c.decodeIfPresent(Bool.self, forKey: .mutedTextContrast) ?? false
        accent = try c.decodeIfPresent(AccentPalette.self, forKey: .accent) ?? .hnOrange
        customAccentHex = try c.decodeIfPresent(UInt32.self, forKey: .customAccentHex) ?? 0xFF6600
        tintMetadataAccent = try c.decodeIfPresent(Bool.self, forKey: .tintMetadataAccent) ?? false
        font = try c.decodeIfPresent(FontChoice.self, forKey: .font) ?? .system
        headlineWeight = try c.decodeIfPresent(HeadlineWeight.self, forKey: .headlineWeight) ?? .semibold
        textSizeOffset = try c.decodeIfPresent(Double.self, forKey: .textSizeOffset) ?? 0
        headlineSizeOffset = try c.decodeIfPresent(Double.self, forKey: .headlineSizeOffset) ?? 0
        commentSizeOffset = try c.decodeIfPresent(Double.self, forKey: .commentSizeOffset) ?? 0
        lineSpacingPreset = try c
            .decodeIfPresent(LineSpacingPreset.self, forKey: .lineSpacingPreset) ?? .balanced
        density = try c.decodeIfPresent(RowDensity.self, forKey: .density) ?? .comfortable
        commentIndentPreset = try c
            .decodeIfPresent(CommentIndentPreset.self, forKey: .commentIndentPreset) ?? .standard
        rowPaddingPoints = try c.decodeIfPresent(Double.self, forKey: .rowPaddingPoints) ?? 12
        lineSpacingPoints = try c.decodeIfPresent(Double.self, forKey: .lineSpacingPoints) ?? 3
        commentIndentPoints = try c.decodeIfPresent(Double.self, forKey: .commentIndentPoints) ?? 6
        storyLayoutStyle = try c
            .decodeIfPresent(StoryLayoutStyle.self, forKey: .storyLayoutStyle) ?? .standard
        if let rawIconStyle = try c.decodeIfPresent(String.self, forKey: .siteIconStyle),
           rawIconStyle == "monochrome"
        {
            siteIconStyle = .small
            siteIconColorMode = try c
                .decodeIfPresent(SiteIconColorMode.self, forKey: .siteIconColorMode) ?? .monochrome
        } else {
            siteIconStyle = try c.decodeIfPresent(SiteIconStyle.self, forKey: .siteIconStyle) ?? .small
            siteIconColorMode = try c
                .decodeIfPresent(SiteIconColorMode.self, forKey: .siteIconColorMode) ?? .fullColor
        }
        threadRailStyle = try c.decodeIfPresent(ThreadRailStyle.self, forKey: .threadRailStyle) ?? .multiColor
        showRankNumbers = try c.decodeIfPresent(Bool.self, forKey: .showRankNumbers) ?? false
        hideScrollIndicators = try c.decodeIfPresent(Bool.self, forKey: .hideScrollIndicators) ?? false
        defaultFeed = try c.decodeIfPresent(HNFeed.self, forKey: .defaultFeed) ?? .top
        linkOpenMode = try c.decodeIfPresent(LinkOpenMode.self, forKey: .linkOpenMode) ?? .inAppSafari
        collapseBrowserBarOnScroll = try c
            .decodeIfPresent(Bool.self, forKey: .collapseBrowserBarOnScroll) ?? true
        openYouTubeExternally = try c.decodeIfPresent(Bool.self, forKey: .openYouTubeExternally) ?? true
        openHNLinksInApp = try c.decodeIfPresent(Bool.self, forKey: .openHNLinksInApp) ?? true
        rowTapBehavior = try c.decodeIfPresent(RowTapBehavior.self, forKey: .rowTapBehavior) ?? .openArticle
        cleanStoryPrefixes = try c.decodeIfPresent(Bool.self, forKey: .cleanStoryPrefixes) ?? false
        trackVisitedStories = try c.decodeIfPresent(Bool.self, forKey: .trackVisitedStories) ?? true
        keepScreenAwake = try c.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? false
        collapseBehavior = try c.decodeIfPresent(CollapseBehavior.self, forKey: .collapseBehavior) ?? .tap
        defaultCommentDepthLimit = try c
            .decodeIfPresent(CommentDepthLimit.self, forKey: .defaultCommentDepthLimit) ?? .all
        showJumpToNextRoot = try c.decodeIfPresent(Bool.self, forKey: .showJumpToNextRoot) ?? true
        showToolbarSearchIcon = try c.decodeIfPresent(Bool.self, forKey: .showToolbarSearchIcon) ?? true
        newCommentHighlightStyle = try c
            .decodeIfPresent(NewCommentHighlightStyle.self, forKey: .newCommentHighlightStyle) ?? .tinted
        dimFlaggedComments = try c.decodeIfPresent(Bool.self, forKey: .dimFlaggedComments) ?? true
        comfortableReadingWidth = try c.decodeIfPresent(Bool.self, forKey: .comfortableReadingWidth) ?? true
        hapticLevel = try c.decodeIfPresent(HapticLevel.self, forKey: .hapticLevel) ?? .full
        storyLeadingSwipe = try c
            .decodeIfPresent(StorySwipeAction.self, forKey: .storyLeadingSwipe) ?? .upvote
        storyTrailingSwipe = try c
            .decodeIfPresent(StorySwipeAction.self, forKey: .storyTrailingSwipe) ?? .bookmark
        blockAIPosts = try c.decodeIfPresent(Bool.self, forKey: .blockAIPosts) ?? false
        hideReadPosts = try c.decodeIfPresent(Bool.self, forKey: .hideReadPosts) ?? false
        disableInfiniteScroll = try c.decodeIfPresent(Bool.self, forKey: .disableInfiniteScroll) ?? false
        stripTrackingParameters = try c.decodeIfPresent(Bool.self, forKey: .stripTrackingParameters) ?? true
        mutedKeywords = try c.decodeIfPresent([String].self, forKey: .mutedKeywords) ?? []
        mutedDomains = try c.decodeIfPresent([String].self, forKey: .mutedDomains) ?? []
        mutedUsers = try c.decodeIfPresent([String].self, forKey: .mutedUsers) ?? []
        prefetchPolicy = try c.decodeIfPresent(PrefetchPolicy.self, forKey: .prefetchPolicy) ?? .wifiOnly
        syncSettingsToiCloud = try c.decodeIfPresent(Bool.self, forKey: .syncSettingsToiCloud) ?? true
    }
}

/// Exportable backup bundle for bookmarks, settings, and usage stats (also supports importing plain
/// Hacker News item ID arrays).
public struct ToiletHackerBackup: Codable, Sendable, Equatable {
    public let version: Int
    public let exportedAt: Date
    public let settings: AppSettings
    public let savedItemIDs: [Int]
    public let usageStats: UsageStats?

    public init(
        version: Int = 1,
        exportedAt: Date = Date(),
        settings: AppSettings,
        savedItemIDs: [Int],
        usageStats: UsageStats? = nil
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.settings = settings
        self.savedItemIDs = savedItemIDs
        self.usageStats = usageStats
    }
}
