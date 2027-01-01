import HNCore
import SwiftUI

/// Clean, calm, thoughtfully structured Settings & Account tab.
/// Distills deep power-user customization into 4 logical sections with original, crystal-clear labels.
public struct SettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var isShowingImportExport = false

    public init() {}

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        AppearanceSettingsView()
                    } label: {
                        settingsHubRow(
                            title: "Appearance",
                            subtitle: appearanceSummary,
                            icon: "paintbrush.fill",
                            color: palette.accent
                        )
                    }
                    .listRowBackground(palette.surface)

                    NavigationLink {
                        AppIconSettingsView()
                    } label: {
                        settingsHubRow(
                            title: "App Icon",
                            subtitle: env.settings.appIcon.title,
                            icon: "app.badge.fill",
                            color: palette.accent
                        )
                    }
                    .listRowBackground(palette.surface)

                    NavigationLink {
                        ReadingSettingsView()
                    } label: {
                        settingsHubRow(
                            title: "Reading & Navigation",
                            subtitle: "\(env.settings.linkOpenMode.title) · \(env.settings.defaultFeed.title)",
                            icon: "book.pages.fill",
                            color: palette.accent
                        )
                    }
                    .listRowBackground(palette.surface)

                    NavigationLink {
                        FiltersSettingsView()
                    } label: {
                        settingsHubRow(
                            title: "Focus & Filters",
                            subtitle: filterSummary,
                            icon: "line.3.horizontal.decrease.circle.fill",
                            color: palette.accent
                        )
                    }
                    .listRowBackground(palette.surface)

                    NavigationLink {
                        DataSettingsView(isShowingImportExport: $isShowingImportExport)
                    } label: {
                        settingsHubRow(
                            title: "Data & Storage",
                            subtitle: env.settings.syncSettingsToiCloud
                                ? "iCloud Sync · \(formattedBytes(env.cacheBytes))"
                                :
                                "Prefetch: \(env.settings.prefetchPolicy.title) · \(formattedBytes(env.cacheBytes))",
                            icon: "internaldrive.fill",
                            color: palette.accent
                        )
                    }
                    .listRowBackground(palette.surface)
                } header: {
                    Text("Preferences")
                }

                Section {
                    HStack {
                        Text("Toilet Hacker")
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                        Text(appVersionLabel)
                            .foregroundStyle(palette.tertiaryText)
                            .monospacedDigit()
                    }
                    .listRowBackground(palette.surface)
                } footer: {
                    Text("Built for speed and clarity. Zero tracking, zero telemetry.")
                }
            }
            .themedListChrome(palette: palette)
            .navigationTitle("Settings")
            .sheet(isPresented: $isShowingImportExport) {
                ImportExportSheet()
                    .tint(palette.accent)
            }
        }
        .tint(palette.accent)
    }

    private var appearanceSummary: String {
        let light = ThemeCatalog.theme(forID: env.settings.lightThemeID, fallbackIsDark: false)
        let dark = ThemeCatalog.theme(forID: env.settings.darkThemeID, fallbackIsDark: true)
        let themeLabel: String = switch env.settings.appearanceMode {
        case .light: light.name
        case .dark: dark.name
        case .system:
            light.id == dark.id ? light.name : "\(light.name) / \(dark.name)"
        }
        return "\(themeLabel) · \(env.settings.font.title)"
    }

    private var filterSummary: String {
        var parts: [String] = []
        if env.settings.blockAIPosts { parts.append("AI filtered") }
        if env.settings.hideReadPosts { parts.append("Hide visited") }
        let customCount = env.settings.mutedKeywords.count + env.settings.mutedDomains.count + env.settings
            .mutedUsers.count
        if customCount > 0 { parts.append("\(customCount) rules") }
        return parts.isEmpty ? "No filters active" : parts.joined(separator: " · ")
    }

    private func settingsHubRow(title: String, subtitle: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.15))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private var appVersionLabel: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        if let build, !build.isEmpty {
            return "v\(short) (\(build))"
        }
        return "v\(short)"
    }

    private func formattedBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }
}

// MARK: - 1. Appearance

private struct AppearanceSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var typography: ThemeTypography {
        ThemeTypography(settings: env.settings)
    }

    private var activeTheme: AppThemeDefinition {
        env.settings.resolvedThemeSelection(systemIsDark: systemColorScheme == .dark).theme
    }

    private var lightTheme: AppThemeDefinition {
        ThemeCatalog.theme(forID: env.settings.lightThemeID, fallbackIsDark: false)
    }

    private var darkTheme: AppThemeDefinition {
        ThemeCatalog.theme(forID: env.settings.darkThemeID, fallbackIsDark: true)
    }

    private var isDarkCurrentlyActive: Bool {
        env.settings.resolvedThemeSelection(systemIsDark: systemColorScheme == .dark).isDark
    }

    private var customColorBinding: Binding<Color> {
        Binding(
            get: { Color(hex: env.settings.customAccentHex) },
            set: { newColor in
                if let hex = newColor.toHexRGB() {
                    env.settings.customAccentHex = hex
                    env.settings.accent = .custom
                    env.settings.useThemeAccent = false
                }
            }
        )
    }

    var body: some View {
        @Bindable var env = env

        Form {
            Section {
                StoryRowView(
                    item: HNItem(
                        id: 1,
                        kind: .story,
                        author: "pg",
                        time: Date().addingTimeInterval(-7200),
                        title: "Show HN: A calm, fast Hacker News reader for iOS",
                        url: URL(string: "https://github.com/toilethacker/ios"),
                        score: 342,
                        descendants: 128
                    ),
                    rank: 1,
                    isRead: false,
                    isUpvoted: true,
                    isBookmarked: true,
                    siteIconStyle: env.settings.siteIconStyle,
                    siteIconColorMode: env.settings.siteIconColorMode,
                    layoutStyle: env.settings.storyLayoutStyle,
                    showRankNumber: env.settings.showRankNumbers,
                    cleanPrefixes: env.settings.cleanStoryPrefixes,
                    tintMetadataAccent: env.settings.tintMetadataAccent,
                    showPreviewPlaceholderImage: true,
                    palette: palette,
                    typography: typography,
                    onTapStory: {},
                    onTapComments: {}
                )
                .listRowInsets(EdgeInsets())
            } header: {
                Text("Live Preview")
            }

            Section {
                Picker("Story Style", selection: $env.settings.storyLayoutStyle) {
                    ForEach(AppSettings.StoryLayoutStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Story Style")
            } footer: {
                Text(env.settings.storyLayoutStyle.summary)
            }

            Section("Theme & Accent") {
                Picker("Mode", selection: $env.settings.appearanceMode) {
                    ForEach(AppSettings.AppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                NavigationLink {
                    ThemeGalleryView(slot: .light)
                } label: {
                    themePairingRow(
                        title: "Light Theme",
                        theme: lightTheme,
                        isDark: false,
                        isActive: !isDarkCurrentlyActive
                    )
                }

                NavigationLink {
                    ThemeGalleryView(slot: .dark)
                } label: {
                    themePairingRow(
                        title: "Dark Theme",
                        theme: darkTheme,
                        isDark: true,
                        isActive: isDarkCurrentlyActive
                    )
                }

                if !activeTheme.usesCustomAccentByDefault {
                    Toggle("Use Theme Accent", isOn: $env.settings.useThemeAccent)
                }

                Toggle("Softer Text Contrast", isOn: $env.settings.mutedTextContrast)

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Accent Color")
                            .font(.subheadline)
                        Spacer()
                        ColorPicker("Custom", selection: customColorBinding, supportsOpacity: false)
                            .labelsHidden()
                    }
                    HStack(spacing: 0) {
                        ForEach(
                            Array(AppSettings.AccentPalette.presetCases.enumerated()),
                            id: \.element.id
                        ) { index, accent in
                            let color = ThemePalette.accentColor(for: accent)
                            let isSwatchSelected = (activeTheme.usesCustomAccentByDefault
                                || !env.settings.useThemeAccent)
                                && env.settings.accent == accent
                            Button {
                                PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
                                env.settings.accent = accent
                                env.settings.useThemeAccent = false
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(color)
                                        .frame(width: 28, height: 28)
                                    if isSwatchSelected {
                                        Circle()
                                            .strokeBorder(Color.primary, lineWidth: 2)
                                            .frame(width: 34, height: 34)
                                    }
                                }
                                .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(accent.title)

                            if index < AppSettings.AccentPalette.presetCases.count - 1 {
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)

                Toggle("Tint Site & Author Labels", isOn: $env.settings.tintMetadataAccent)
            }

            Section("Typography & Layout") {
                Picker("Typeface", selection: $env.settings.font) {
                    ForEach(AppSettings.FontChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }

                Picker("Headline Weight", selection: $env.settings.headlineWeight) {
                    ForEach(AppSettings.HeadlineWeight.allCases) { weight in
                        Text(weight.title).tag(weight)
                    }
                }

                NavigationLink("Sizing & Spacing") {
                    SizingSpacingSettingsView()
                }

                Toggle("Show Rank Numbers", isOn: $env.settings.showRankNumbers)
                Toggle("Hide Scroll Indicators", isOn: $env.settings.hideScrollIndicators)
            }

            Section("Site Icons") {
                Picker("Size", selection: $env.settings.siteIconStyle) {
                    ForEach(AppSettings.SiteIconStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                if env.settings.siteIconStyle != .off {
                    Picker("Style", selection: $env.settings.siteIconColorMode) {
                        ForEach(AppSettings.SiteIconColorMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }

            Section("Thread Rails") {
                Picker("Thread Guide Rails", selection: $env.settings.threadRailStyle) {
                    ForEach(AppSettings.ThreadRailStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
            }
        }
        .themedListChrome(palette: palette)
        .navigationTitle("Appearance")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func themePairingRow(
        title: String,
        theme: AppThemeDefinition,
        isDark: Bool,
        isActive: Bool
    ) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .foregroundStyle(palette.primaryText)
                    if isActive {
                        Text("Active")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(palette.accent.opacity(0.14)))
                    }
                }
                Text(theme.name)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.secondaryText)
            }
            Spacer(minLength: 8)
            ThemeSwatchPill(theme: theme, isDark: isDark)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 1b. Sizing & Spacing

private struct SizingSpacingSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var typography: ThemeTypography {
        ThemeTypography(settings: env.settings)
    }

    var body: some View {
        @Bindable var env = env

        Form {
            Section("Live Preview") {
                VStack(spacing: 0) {
                    StoryRowView(
                        item: HNItem(
                            id: 1,
                            author: "pg",
                            time: Date().addingTimeInterval(-3600),
                            title: "Designing calm, fast software for everyday reading",
                            url: URL(string: "https://paulgraham.com/design.html"),
                            score: 412,
                            descendants: 96
                        ),
                        isRead: false,
                        isUpvoted: false,
                        isBookmarked: false,
                        siteIconStyle: env.settings.siteIconStyle,
                        siteIconColorMode: env.settings.siteIconColorMode,
                        layoutStyle: env.settings.storyLayoutStyle,
                        showRankNumber: env.settings.showRankNumbers,
                        cleanPrefixes: env.settings.cleanStoryPrefixes,
                        tintMetadataAccent: env.settings.tintMetadataAccent,
                        showPreviewPlaceholderImage: true,
                        palette: palette,
                        typography: typography,
                        onTapStory: {},
                        onTapComments: {}
                    )
                    Rectangle().fill(palette.separator).frame(height: 0.5)
                    previewCommentRow(
                        id: 2,
                        author: "dang",
                        text: "Notice how line spacing, padding, and nesting indent adjust live.",
                        depth: 0
                    )
                    previewCommentRow(
                        id: 3,
                        author: "tptacek",
                        text: "Tighter reply indent gives nested threads much more room to breathe.",
                        depth: 1
                    )
                    previewCommentRow(
                        id: 4,
                        author: "patio11",
                        text: "Even three levels deep stays super readable on a phone screen.",
                        depth: 2
                    )
                }
                .listRowInsets(EdgeInsets())
            }

            Section("Text Sizing") {
                Stepper(
                    "Overall Scale",
                    value: $env.settings.textSizeOffset,
                    in: -2 ... 4,
                    step: 1
                )
                Stepper(
                    "Headline Size",
                    value: $env.settings.headlineSizeOffset,
                    in: -2 ... 4,
                    step: 1
                )
                Stepper(
                    "Comment Size",
                    value: $env.settings.commentSizeOffset,
                    in: -2 ... 4,
                    step: 1
                )
            }

            Section("Spacing & Padding") {
                Stepper(
                    "Row Padding",
                    value: $env.settings.rowPaddingPoints,
                    in: 4 ... 24,
                    step: 2
                )

                Stepper(
                    "Line Spacing",
                    value: $env.settings.lineSpacingPoints,
                    in: 0 ... 10,
                    step: 1
                )

                Stepper(
                    "Reply Indent",
                    value: $env.settings.commentIndentPoints,
                    in: 4 ... 20,
                    step: 1
                )
            }

            Section {
                Button("Reset Sizing & Spacing to Default") {
                    env.settings.textSizeOffset = 0
                    env.settings.headlineSizeOffset = 0
                    env.settings.commentSizeOffset = 0
                    env.settings.rowPaddingPoints = 12
                    env.settings.lineSpacingPoints = 3
                    env.settings.commentIndentPoints = 6
                }
            }
        }
        .themedListChrome(palette: palette)
        .navigationTitle("Sizing & Spacing")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func previewCommentRow(
        id: Int,
        author: String,
        text: String,
        depth: Int
    ) -> some View {
        CommentRowView(
            row: FlatCommentRow(
                id: id,
                item: HNItem(
                    id: id,
                    kind: .comment,
                    author: author,
                    time: Date().addingTimeInterval(-1200),
                    text: text
                ),
                depth: depth,
                parentID: depth > 0 ? id - 1 : 1,
                rootID: 2,
                descendantCount: 0,
                blocks: HNHTMLParser.parse(text),
                searchableText: "",
                isOP: false,
                isNewSinceLastVisit: false
            ),
            isCollapsed: false,
            isUpvoted: false,
            isBookmarked: false,
            isOwnComment: false,
            railStyle: env.settings.threadRailStyle,
            tintMetadataAccent: env.settings.tintMetadataAccent,
            dimFlagged: false,
            highlightQuery: nil,
            palette: palette,
            typography: typography,
            onTapCollapse: {},
            onOpenURL: { _ in },
            onTapAuthor: { _ in },
            onReply: {},
            onUpvote: {},
            onToggleSave: {},
            onPeekAncestors: {},
            onSelectText: {},
            onCollapseToTop: {},
            onEdit: {},
            onDelete: {},
            onFlag: {}
        )
    }
}

// MARK: - 2. Reading & Navigation

private struct ReadingSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    var body: some View {
        @Bindable var env = env

        Form {
            Section("Stories") {
                Picker("Startup Feed", selection: $env.settings.defaultFeed) {
                    ForEach(HNFeed.primaryFeeds) { feed in
                        Text(feed.title).tag(feed)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Story Tap Action")
                        .font(.subheadline)
                    Picker("Story Tap Action", selection: $env.settings.rowTapBehavior) {
                        ForEach(AppSettings.RowTapBehavior.allCases) { behavior in
                            Text(behavior.title).tag(behavior)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 2)

                Toggle("Badge Show / Ask Prefixes", isOn: $env.settings.cleanStoryPrefixes)
                Toggle("Dim Visited Stories", isOn: $env.settings.trackVisitedStories)
                Toggle("Keep Screen Awake", isOn: $env.settings.keepScreenAwake)
            }

            Section {
                Picker("Default Reply Depth", selection: $env.settings.defaultCommentDepthLimit) {
                    ForEach(AppSettings.CommentDepthLimit.allCases) { limit in
                        Text(limit.title).tag(limit)
                    }
                }

                Picker("New Comments", selection: $env.settings.newCommentHighlightStyle) {
                    ForEach(AppSettings.NewCommentHighlightStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }

                Picker("Collapse Behavior", selection: $env.settings.collapseBehavior) {
                    ForEach(AppSettings.CollapseBehavior.allCases) { behavior in
                        Text(behavior.title).tag(behavior)
                    }
                }

                Toggle("Floating Comment Button", isOn: $env.settings.showJumpToNextRoot)
                Toggle("Toolbar Search Button", isOn: $env.settings.showToolbarSearchIcon)
                Toggle("Dim Flagged Comments", isOn: $env.settings.dimFlaggedComments)
                Toggle("Comfortable Line Width", isOn: $env.settings.comfortableReadingWidth)
            } header: {
                Text("Discussions")
            } footer: {
                let note = "Hide deeper replies behind an inline 'more replies' row. "
                    + "Tap 'N New' in the header to jump between new comments."
                Text(note)
            }

            Section("Links & Browser") {
                Picker("Link Handling", selection: $env.settings.linkOpenMode) {
                    ForEach(AppSettings.LinkOpenMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                if env.settings.linkOpenMode != .externalBrowser {
                    Toggle("Auto-Hide Browser Bars", isOn: $env.settings.collapseBrowserBarOnScroll)
                }

                Toggle("Open YouTube in App", isOn: $env.settings.openYouTubeExternally)
                Toggle("Open HN Links in App", isOn: $env.settings.openHNLinksInApp)
                Toggle("Clean Tracking Parameters", isOn: $env.settings.stripTrackingParameters)

                NavigationLink {
                    SafariExtensionGuideView()
                } label: {
                    LabeledContent("Safari Link Takeover", value: "news.ycombinator.com")
                }
            }

            Section {
                Picker("Feed Swipe Right", selection: $env.settings.storyLeadingSwipe) {
                    ForEach(AppSettings.StorySwipeAction.allCases) { action in
                        Label(action.title, systemImage: action.systemImage).tag(action)
                    }
                }

                Picker("Feed Swipe Left", selection: $env.settings.storyTrailingSwipe) {
                    ForEach(AppSettings.StorySwipeAction.allCases) { action in
                        Label(action.title, systemImage: action.systemImage).tag(action)
                    }
                }

                Picker("Tactile Feedback", selection: $env.settings.hapticLevel) {
                    ForEach(AppSettings.HapticLevel.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
            } header: {
                Text("Gestures & Feel")
            } footer: {
                let help = "Swipe right on comments to upvote or save; swipe left to reply or collapse to top."
                Text(help)
            }
        }
        .themedListChrome(palette: palette)
        .navigationTitle("Reading & Navigation")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct SafariExtensionGuideView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    var body: some View {
        Form {
            Section {
                stepRow(
                    number: "1",
                    title: "Open Safari Extensions",
                    detail: "Go to iOS Settings -> Apps -> Safari -> Extensions -> Toilet Hacker."
                )
                stepRow(
                    number: "2",
                    title: "Enable Extension",
                    detail: "Turn on Allow Extension, then allow news.ycombinator.com."
                )
                stepRow(
                    number: "3",
                    title: "Pick Your Mode in Safari",
                    detail: "Tap the extension button in Safari's address bar anytime to switch between Auto, Banner, or Off."
                )
            } header: {
                Text("How to Enable")
            }

            Section {
                modeRow(
                    icon: "bolt.fill",
                    title: "Auto",
                    detail: "Immediately opens news.ycombinator.com links in Toilet Hacker, with automatic back-button loop protection."
                )
                modeRow(
                    icon: "rectangle.bottomthird.inset.filled",
                    title: "Banner",
                    detail: "Stays in Safari and shows a quiet floating 'Open in Toilet Hacker' pill when you want it."
                )
                modeRow(
                    icon: "hand.raised.fill",
                    title: "Off",
                    detail: "Pauses link takeover completely without leaving Safari."
                )
            } header: {
                Text("Configurable Modes")
            } footer: {
                Text(
                    "You can also toggle Stories & Comments, User Profiles, and Feeds independently inside Safari's extension menu."
                )
            }

            Section {
                #if os(iOS)
                    Button {
                        PlatformURLOpener.openSafariExtensionSettings()
                    } label: {
                        Label("Open Safari Extension Settings", systemImage: "safari")
                    }
                #endif

                if let hnURL = URL(string: "https://news.ycombinator.com") {
                    Button {
                        PlatformURLOpener.openExternally(hnURL)
                    } label: {
                        Label("Test news.ycombinator.com in Safari", systemImage: "arrow.up.right.square")
                    }
                }
            }
        }
        .navigationTitle("Safari Link Takeover")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func stepRow(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(palette.accent))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func modeRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.accent)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 3. Focus & Filters

private struct FiltersSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    var body: some View {
        @Bindable var env = env

        Form {
            Section {
                Toggle("Filter AI Headlines", isOn: $env.settings.blockAIPosts)
                Toggle("Hide Visited Stories", isOn: $env.settings.hideReadPosts)
                Toggle("Manual Page Loading", isOn: $env.settings.disableInfiniteScroll)
            } header: {
                Text("Mindful Reading")
            } footer: {
                let help = "Filtered stories stay inspectable from the quiet \"Review\" banner above your feed. "
                    + "Manual Page Loading replaces infinite scroll with a \"Load More\" button."
                Text(help)
            }

            Section("Custom Mute Rules") {
                NavigationLink {
                    StringListEditorView(
                        title: "Muted Keywords",
                        placeholder: "e.g. crypto",
                        items: $env.settings.mutedKeywords
                    )
                } label: {
                    LabeledContent("Muted Keywords", value: "\(env.settings.mutedKeywords.count)")
                }

                NavigationLink {
                    StringListEditorView(
                        title: "Muted Domains",
                        placeholder: "e.g. medium.com",
                        items: $env.settings.mutedDomains
                    )
                } label: {
                    LabeledContent("Muted Domains", value: "\(env.settings.mutedDomains.count)")
                }

                NavigationLink {
                    StringListEditorView(
                        title: "Muted Authors",
                        placeholder: "e.g. username",
                        items: $env.settings.mutedUsers
                    )
                } label: {
                    LabeledContent("Muted Authors", value: "\(env.settings.mutedUsers.count)")
                }
            }
        }
        .themedListChrome(palette: palette)
        .navigationTitle("Focus & Filters")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct StringListEditorView: View {
    let title: String
    let placeholder: String
    @Binding var items: [String]
    @State private var draft = ""

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField(placeholder, text: $draft)
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                    #endif
                        .autocorrectionDisabled()
                        .onSubmit { addItem() }
                    Button("Add") { addItem() }
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section {
                if items.isEmpty {
                    Text("No entries yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(items, id: \.self) { item in
                        Text(item)
                    }
                    .onDelete { offsets in
                        items.remove(atOffsets: offsets)
                    }
                }
            }
        }
        .navigationTitle(title)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func addItem() {
        let cleaned = draft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { return }
        if !items.contains(cleaned) {
            items.append(cleaned)
        }
        draft = ""
    }
}

// MARK: - 4. Data & Storage

private struct DataSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Binding var isShowingImportExport: Bool

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    var body: some View {
        @Bindable var env = env

        Form {
            Section {
                Toggle("Sync Settings via iCloud", isOn: $env.settings.syncSettingsToiCloud)
                if env.settings.syncSettingsToiCloud {
                    LabeledContent(
                        "Last Synced",
                        value: env.lastCloudSyncDate.map {
                            $0.formatted(date: .abbreviated, time: .shortened)
                        } ?? "Pending"
                    )
                    Button {
                        Task { await env.syncSettingsWithiCloud(showFeedback: true) }
                    } label: {
                        if env.isSyncingCloud {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Syncing...")
                            }
                        } else {
                            Label("Sync Now", systemImage: "arrow.triangle.2.circlepath.icloud")
                        }
                    }
                    .disabled(env.isSyncingCloud)
                }
            } header: {
                Text("iCloud Sync")
            } footer: {
                Text(
                    "Automatically syncs your appearance, reading, and filter preferences to iCloud "
                        + "so they restore when you switch devices. You can also save a backup file to iCloud Drive below."
                )
            }

            Section {
                Picker("Warm Top Discussions", selection: $env.settings.prefetchPolicy) {
                    ForEach(AppSettings.PrefetchPolicy.allCases) { policy in
                        Text(policy.title).tag(policy)
                    }
                }
            } header: {
                Text("Performance")
            } footer: {
                Text(
                    "Prefetches comment trees for top stories in the background so threads open instantaneously."
                )
            }

            Section("Local Storage") {
                LabeledContent(
                    "Cached Data",
                    value: ByteCountFormatter.string(fromByteCount: max(0, env.cacheBytes), countStyle: .file)
                )
                Button("Clear Cached Feeds & Threads") {
                    Task { await env.clearCache() }
                }
                Button("Clear Reading History", role: .destructive) {
                    Task { await env.clearReadHistory() }
                }
            }

            Section("Backup & Restore") {
                Button {
                    isShowingImportExport = true
                } label: {
                    Label("Backup & Restore Files", systemImage: "arrow.up.arrow.down.circle")
                }
            }
        }
        .themedListChrome(palette: palette)
        .navigationTitle("Data & Storage")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private extension View {
    func themedListChrome(palette: ThemePalette) -> some View {
        scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .environment(\.colorScheme, palette.isDark ? .dark : .light)
    }
}
