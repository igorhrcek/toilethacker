import Foundation
import SwiftUI
import Testing
@testable import HNCore
@testable import HNUI

private final class SettingsTestHTTP: HTTPClientProtocol, @unchecked Sendable {
    let handler: @Sendable (HTTPRequest) throws -> HTTPResponse
    init(_ handler: @escaping @Sendable (HTTPRequest) throws -> HTTPResponse) {
        self.handler = handler
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        try handler(request)
    }
}

@Suite("Exhaustive Settings Verification")
@MainActor
struct AllSettingsTests {

    // MARK: - 1. Appearance Settings

    @Test func themeSurfaceModesAndMutedTextContrast() {
        for mode in AppSettings.ThemeMode.allCases {
            var normal = AppSettings()
            normal.theme = mode
            normal.mutedTextContrast = false

            var muted = normal
            muted.mutedTextContrast = true

            let normalPalette = ThemePalette.resolve(settings: normal, systemColorScheme: .dark)
            let mutedPalette = ThemePalette.resolve(settings: muted, systemColorScheme: .dark)

            #expect(normalPalette.primaryText != mutedPalette.primaryText)
        }
        #expect(AppSettings.ThemeMode.system.preferredColorScheme == nil)
        #expect(AppSettings.ThemeMode.light.preferredColorScheme == .light)
        #expect(AppSettings.ThemeMode.paper.preferredColorScheme == .light)
        #expect(AppSettings.ThemeMode.dark.preferredColorScheme == .dark)
        #expect(AppSettings.ThemeMode.oledBlack.preferredColorScheme == .dark)
    }

    @Test func accentPresetsAndCustomHexRoundTrip() {
        let presetColors = AppSettings.AccentPalette.presetCases.map {
            ThemePalette.accentColor(for: $0)
        }
        #expect(Set(presetColors.compactMap { $0.toHexRGB() }).count == presetColors.count)

        var custom = AppSettings()
        custom.accent = .custom
        custom.customAccentHex = 0x34A853
        let palette = ThemePalette.resolve(settings: custom, systemColorScheme: .light)
        #expect(palette.accent.toHexRGB() == 0x34A853)
        #expect(palette.upvote.toHexRGB() == 0x34A853)
    }

    @Test func typographySizingLineSpacingDensityAndIndentSettings() {
        let defaults = AppSettings()
        #expect(defaults.commentIndentPoints == 6)
        #expect(ThemeTypography(settings: defaults).commentIndentStep == 6)

        var compact = AppSettings()
        compact.font = .serif
        compact.headlineWeight = .regular
        compact.textSizeOffset = -1
        compact.headlineSizeOffset = -1
        compact.commentSizeOffset = -1
        compact.lineSpacingPoints = 0
        compact.rowPaddingPoints = 4
        compact.commentIndentPoints = 4

        var spacious = AppSettings()
        spacious.font = .mono
        spacious.headlineWeight = .bold
        spacious.textSizeOffset = 2
        spacious.headlineSizeOffset = 2
        spacious.commentSizeOffset = 2
        spacious.lineSpacingPoints = 10
        spacious.rowPaddingPoints = 24
        spacious.commentIndentPoints = 20

        let tCompact = ThemeTypography(settings: compact)
        let tSpacious = ThemeTypography(settings: spacious)

        #expect(tCompact.design == .serif)
        #expect(tSpacious.design == .monospaced)
        #expect(tCompact.headlineWeight == .regular)
        #expect(tSpacious.headlineWeight == .bold)
        #expect(tCompact.lineSpacing == 0)
        #expect(tSpacious.lineSpacing == 10)
        #expect(tCompact.rowVerticalPadding == 4)
        #expect(tSpacious.rowVerticalPadding == 24)
        #expect(tCompact.commentIndentStep == 4)
        #expect(tSpacious.commentIndentStep == 20)
    }

    @Test func siteIconStylesHaveDistinctSizesColorModesAndLegacyMigration() throws {
        #expect(FaviconView.dimension(for: .off) == 0)
        #expect(FaviconView.dimension(for: .small) == 14)
        #expect(FaviconView.dimension(for: .large) == 28)
        #expect(FaviconView.dimension(for: .large) == FaviconView.dimension(for: .small) * 2)
        #expect(AppSettings.SiteIconColorMode.allCases == [.fullColor, .monochrome])

        // Legacy JSON using old `"siteIconStyle": "monochrome"` migrates cleanly to small + monochrome
        let legacyJSON = Data(#"{"siteIconStyle":"monochrome"}"#.utf8)
        let migrated = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        #expect(migrated.siteIconStyle == .small)
        #expect(migrated.siteIconColorMode == .monochrome)
    }

    @Test func threadRailStylesResolveCorrectly() {
        let palette = ThemePalette.resolve(
            mode: .dark,
            accent: .hnOrange,
            systemColorScheme: .dark
        )
        #expect(palette.depthGuideColor(for: 0, style: .multiColor) == .clear)
        #expect(palette.depthGuideColor(for: 2, style: .off) == .clear)
        #expect(palette.depthGuideColor(for: 1, style: .multiColor) != palette.depthGuideColor(
            for: 2,
            style: .multiColor
        ))
        #expect(palette.depthGuideColor(for: 1, style: .accent) == palette.depthGuideColor(
            for: 2,
            style: .accent
        ))
        #expect(palette.depthGuideColor(for: 1, style: .subtleGray) != palette.depthGuideColor(
            for: 1,
            style: .accent
        ))
    }

    // MARK: - 2. Reading & Navigation Settings

    @Test func cleanStoryPrefixesExtractsBadgesForShowAskAndTell() {
        let showOff = StoryRowView.parseTitle("Show HN: Fast Reader", cleanPrefixes: false)
        #expect(showOff.badge == nil)
        #expect(showOff.headline == "Show HN: Fast Reader")

        let showOn = StoryRowView.parseTitle("Show HN: Fast Reader", cleanPrefixes: true)
        #expect(showOn.badge == "Show")
        #expect(showOn.headline == "Fast Reader")

        let askOn = StoryRowView.parseTitle("Ask HN: Best SQLite tricks?", cleanPrefixes: true)
        #expect(askOn.badge == "Ask")
        #expect(askOn.headline == "Best SQLite tricks?")

        let tellOn = StoryRowView.parseTitle("Tell HN: Thank you", cleanPrefixes: true)
        #expect(tellOn.badge == "Tell")
        #expect(tellOn.headline == "Thank you")

        let plain = StoryRowView.parseTitle("Regular article title", cleanPrefixes: true)
        #expect(plain.badge == nil)
        #expect(plain.headline == "Regular article title")
    }

    @Test func linkHandlingTrackingStrippingBarCollapsingAndYouTubeRouting() throws {
        let store = try SQLiteStore(path: ":memory:")
        let repo = HNRepository(
            http: SettingsTestHTTP { _ in HTTPResponse(statusCode: 200) },
            sessionStore: InMemorySessionStore(),
            store: store
        )
        let env = AppEnvironment(repository: repo)

        // 1. In-App Safari + tracking stripping + bar collapsing enabled
        env.settings.linkOpenMode = .inAppSafari
        env.settings.stripTrackingParameters = true
        env.settings.collapseBrowserBarOnScroll = true
        let dirtyURL = try #require(URL(string: "https://example.com/post?id=7&utm_source=hn&fbclid=abc"))
        env.openArticleURL(dirtyURL)
        #expect(env.presentedURL?.url.absoluteString == "https://example.com/post?id=7")
        #expect(env.presentedURL?.entersReader == false)
        #expect(env.presentedURL?.barCollapsingEnabled == true)

        // 2. Safari Reader + bar collapsing disabled + tracking stripping disabled
        env.settings.linkOpenMode = .inAppReader
        env.settings.stripTrackingParameters = false
        env.settings.collapseBrowserBarOnScroll = false
        env.openArticleURL(dirtyURL)
        #expect(env.presentedURL?.url.absoluteString == dirtyURL.absoluteString)
        #expect(env.presentedURL?.entersReader == true)
        #expect(env.presentedURL?.barCollapsingEnabled == false)

        // 3. YouTube external routing vs in-app
        env.presentedURL = nil
        env.settings.linkOpenMode = .inAppSafari
        env.settings.openYouTubeExternally = false
        let ytURL = try #require(URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ"))
        env.openArticleURL(ytURL)
        #expect(env.presentedURL?.url == ytURL)
    }

    @Test func collapseBehaviorAndHapticLevelComputedFlags() {
        var settings = AppSettings()
        settings.collapseBehavior = .tap
        #expect(settings.tapCommentToCollapse == true)

        settings.collapseBehavior = .swipeOnly
        #expect(settings.tapCommentToCollapse == false)

        settings.collapseBehavior = .off
        #expect(settings.tapCommentToCollapse == false)

        settings.hapticLevel = .full
        #expect(settings.hapticsEnabled == true)
        #expect(settings.subtleHapticsOnly == false)

        settings.hapticLevel = .subtle
        #expect(settings.hapticsEnabled == true)
        #expect(settings.subtleHapticsOnly == true)

        settings.hapticLevel = .off
        #expect(settings.hapticsEnabled == false)
    }

    @Test func startupFeedLoadsConfiguredDefaultFeed() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let mock = SettingsTestHTTP { req in
            if req.url.absoluteString.contains("askstories.json") {
                return HTTPResponse(statusCode: 200, data: Data("[42]".utf8))
            }
            if req.url.absoluteString.contains("item/42.json") {
                let json = #"{"id":42,"type":"story","by":"pg","time":1700000000,"title":"Ask HN: Fast?","score":10,"descendants":2}"#
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            return HTTPResponse(statusCode: 404)
        }
        let repo = HNRepository(http: mock, sessionStore: InMemorySessionStore(), store: store)
        var initial = AppSettings()
        initial.defaultFeed = .ask
        let env = AppEnvironment(repository: repo, initialSettings: initial)

        let vm = FeedViewModel()
        await vm.loadInitial(using: env)
        #expect(vm.selectedFeed == .ask)
        #expect(vm.rawItems.map(\.id) == [42])
    }

    // MARK: - 3. Full Codable Round-Trip of Every Setting

    @Test func appIconChoicesExposeAllNineIconsWithAlternateNames() {
        let all = AppSettings.AppIconChoice.allCases
        #expect(all.count == 9)
        #expect(AppSettings.AppIconChoice.codeRoll.alternateIconName == nil)
        #expect(AppSettings.AppIconChoice.darkRoll.alternateIconName == "AppIconDarkRoll")
        #expect(AppSettings.AppIconChoice.stallHacker.alternateIconName == "AppIconStallHacker")
        #expect(AppSettings.AppIconChoice.porcelainThrone.alternateIconName == "AppIconPorcelainThrone")
        #expect(AppSettings.AppIconChoice.theThinker.alternateIconName == "AppIconTheThinker")
        #expect(AppSettings.AppIconChoice.cyberThrone.alternateIconName == "AppIconCyberThrone")
        #expect(AppSettings.AppIconChoice.tileTerminal.alternateIconName == "AppIconTileTerminal")
        #expect(AppSettings.AppIconChoice.occupiedStall.alternateIconName == "AppIconOccupiedStall")
        #expect(AppSettings.AppIconChoice.classicY.alternateIconName == "AppIconClassicY")

        #expect(AppSettings.AppIconChoice.from(systemAlternateIconName: nil) == .codeRoll)
        #expect(AppSettings.AppIconChoice.from(systemAlternateIconName: "AppIconCodeRoll") == .codeRoll)
        #expect(AppSettings.AppIconChoice.from(systemAlternateIconName: "AppIconDarkRoll") == .darkRoll)
        for choice in all {
            #expect(
                AppSettings.AppIconChoice.from(systemAlternateIconName: choice.alternateIconName)
                    == choice
            )
        }
    }

    @Test func everySettingPersistsThroughSQLiteRoundTrip() async throws {
        let store = try SQLiteStore(path: ":memory:")
        var s = AppSettings()
        s.appIcon = .occupiedStall
        s.appearanceMode = .dark
        s.lightThemeID = "catppuccin-latte"
        s.darkThemeID = "dracula"
        s.useThemeAccent = false
        s.theme = .paper
        s.mutedTextContrast = true
        s.accent = .custom
        s.customAccentHex = 0x112233
        s.tintMetadataAccent = true
        s.font = .serif
        s.headlineWeight = .bold
        s.textSizeOffset = 2
        s.headlineSizeOffset = 1
        s.commentSizeOffset = -1
        s.rowPaddingPoints = 20
        s.lineSpacingPoints = 7
        s.commentIndentPoints = 18
        s.lineSpacingPreset = .airy
        s.density = .spacious
        s.commentIndentPreset = .wide
        s.storyLayoutStyle = .full
        s.newCommentHighlightStyle = .badgeOnly
        s.siteIconStyle = .large
        s.siteIconColorMode = .monochrome
        s.threadRailStyle = .accent
        s.showRankNumbers = true
        s.hideScrollIndicators = true
        s.defaultFeed = .best
        s.linkOpenMode = .inAppReader
        s.collapseBrowserBarOnScroll = false
        s.openYouTubeExternally = false
        s.openHNLinksInApp = false
        s.rowTapBehavior = .openComments
        s.cleanStoryPrefixes = true
        s.trackVisitedStories = false
        s.keepScreenAwake = true
        s.collapseBehavior = .swipeOnly
        s.defaultCommentDepthLimit = .level2
        s.showJumpToNextRoot = false
        s.showToolbarSearchIcon = false
        s.dimFlaggedComments = false
        s.comfortableReadingWidth = false
        s.hapticLevel = .subtle
        s.storyLeadingSwipe = .hide
        s.storyTrailingSwipe = .openComments
        s.blockAIPosts = true
        s.hideReadPosts = true
        s.disableInfiniteScroll = true
        s.stripTrackingParameters = false
        s.mutedKeywords = ["crypto"]
        s.mutedDomains = ["medium.com"]
        s.mutedUsers = ["troll"]
        s.prefetchPolicy = .off

        try await store.saveSettings(s)
        let loaded = await store.loadSettings()
        #expect(loaded == s)
    }

    @Test func userProfileActivityKindsCoverAllSevenSections() {
        let all = HNRepository.UserActivityKind.allCases
        #expect(all.count == 7)
        #expect(all.filter(\.requiresOwnAccount).count == 3)
        #expect(all.filter { !$0.requiresOwnAccount }.count == 4)
    }

    @Test func articlePreviewFetcherExtractsOpenGraphAndTwitterImages() throws {
        let base = try #require(URL(string: "https://example.com/posts/microvms"))

        let ogHTML = """
        <html><head>
        <meta content="https://cdn.example.com/hero.jpg?w=1200&amp;q=80" property="og:image" />
        </head></html>
        """
        #expect(
            ArticlePreviewFetcher.extractFeaturedImageURL(from: ogHTML, baseURL: base)?.absoluteString
                == "https://cdn.example.com/hero.jpg?w=1200&q=80"
        )

        let relativeTwitterHTML = """
        <html><head>
        <meta name="twitter:image" content="/images/banner.png">
        </head></html>
        """
        #expect(
            ArticlePreviewFetcher.extractFeaturedImageURL(from: relativeTwitterHTML, baseURL: base)?
                .absoluteString
                == "https://example.com/images/banner.png"
        )

        let svgOnlyHTML = """
        <html><head><meta property="og:image" content="https://example.com/logo.svg"></head></html>
        """
        #expect(ArticlePreviewFetcher.extractFeaturedImageURL(from: svgOnlyHTML, baseURL: base) == nil)
        #expect(AppSettings.StoryLayoutStyle.allCases == [.compact, .standard, .full])
        #expect(AppSettings.NewCommentHighlightStyle.allCases == [.tinted, .badgeOnly, .off])
    }

    @Test func newCommentNavigationCyclesAndExpandsCollapsedAncestors() {
        let newNested = HNItem(id: 11, kind: .comment, author: "bob", text: "New reply", parentID: 10)
        let parent = HNItem(
            id: 10,
            kind: .comment,
            author: "alice",
            text: "Old parent",
            parentID: 1,
            kids: [11],
            children: [newNested]
        )
        let newRoot = HNItem(id: 20, kind: .comment, author: "carol", text: "New root", parentID: 1)
        let story = HNItem(
            id: 1,
            kind: .story,
            author: "pg",
            title: "Test",
            kids: [10, 20],
            children: [parent, newRoot]
        )

        let engine = CommentTreeEngine(story: story, previouslySeenIDs: [10])
        let vm = ThreadViewModel(story: story)
        vm.engine = engine
        vm.visibleRows = engine.visibleRows

        #expect(vm.newCommentCount == 2)
        vm.toggleCollapse(10, haptics: false)
        #expect(vm.visibleRows.contains(where: { $0.id == 11 }) == false)

        // First jump targets nested new comment 11 and auto-expands parent 10
        let first = vm.stepNextNewComment()
        #expect(first == 11)
        #expect(vm.visibleRows.contains(where: { $0.id == 11 }) == true)

        // Second jump targets new root comment 20, then wraps back to 11
        #expect(vm.stepNextNewComment() == 20)
        #expect(vm.stepNextNewComment() == 11)
    }

    @Test func defaultCommentDepthLimitHidesDeeperRepliesBehindLoadMoreRow() {
        let leaf = HNItem(id: 30, kind: .comment, author: "carol", text: "Depth 2 reply", parentID: 20)
        let mid = HNItem(
            id: 20,
            kind: .comment,
            author: "bob",
            text: "Depth 1 reply",
            parentID: 10,
            kids: [30],
            children: [leaf]
        )
        let root = HNItem(
            id: 10,
            kind: .comment,
            author: "alice",
            text: "Depth 0 root",
            parentID: 1,
            kids: [20],
            children: [mid]
        )
        let story = HNItem(id: 1, kind: .story, author: "pg", title: "Test", kids: [10], children: [root])

        #expect(AppSettings.CommentDepthLimit.all.maxVisibleDepth == nil)
        #expect(AppSettings.CommentDepthLimit.level1.maxVisibleDepth == 0)
        #expect(AppSettings.CommentDepthLimit.level2.maxVisibleDepth == 1)

        var engine = CommentTreeEngine(
            story: story,
            defaultMaxDepth: AppSettings.CommentDepthLimit.level1.maxVisibleDepth
        )
        #expect(engine.visibleDisplayRows.count == 2)
        #expect(engine.visibleDisplayRows[1] == .loadMoreReplies(parentID: 10, depth: 1, hiddenCount: 2))
        #expect(engine.visibleRows.map(\.id) == [10])

        engine.revealHiddenReplies(under: 10)
        #expect(engine.visibleRows.map(\.id) == [10, 20, 30])
        #expect(engine.visibleDisplayRows.count == 3)
    }

    @Test func webThreadParserPreservesFlaggedCommentsAndNestedLiveReplies() {
        let sampleHTML = """
        <tr class="athing comtr" id="51138945"><td><table><tr>
        <td class="ind" indent="0"></td>
        <td><span class="comhead"><a href="user?id=foohis">foohis</a>
        <span class="age" title="2026-12-31T21:21:08">23 hours ago</span></span>
        <div class="comment noshow">[flagged]<div class="reply"></div></div></td>
        </tr></table></td></tr>
        <tr class="athing comtr noshow" id="51138992"><td><table><tr>
        <td class="ind" indent="1"></td>
        <td><span class="comhead"><a href="user?id=fn-mote">fn-mote</a>
        <span class="age" title="2026-12-31T21:25:46">22 hours ago</span></span>
        <div class="comment"><div class="commtext c00">Is this /s? Seems like a bad joke.</div><div class="reply"></div></div></td>
        </tr></table></td></tr>
        """

        let result = HNPageParser.parseWebThreadComments(fromHTML: sampleHTML, storyID: 51_136_885)
        #expect(result.hasMorePages == false)
        #expect(result.comments.count == 1)
        let flagged = result.comments[0]
        #expect(flagged.id == 51_138_945)
        #expect(flagged.author == "foohis")
        #expect(flagged.isDead == true)
        #expect(flagged.text == "[flagged]")
        #expect(flagged.children.count == 1)

        let reply = flagged.children[0]
        #expect(reply.id == 51_138_992)
        #expect(reply.author == "fn-mote")
        #expect(reply.isDead == false)
        #expect(reply.text == "Is this /s? Seems like a bad joke.")

        // Ensure CommentTreeEngine retains the flagged parent AND its nested live reply
        let story = HNItem(
            id: 51_136_885,
            kind: .story,
            author: "op",
            title: "Test",
            children: result.comments
        )
        let engine = CommentTreeEngine(story: story)
        #expect(engine.allRows.map(\.id) == [51_138_945, 51_138_992])
    }

    @Test func widgetAndSafariDeepLinksRouteItemsUsersAndFeeds() throws {
        let store = try SQLiteStore(path: ":memory:")
        let repo = HNRepository(
            http: SettingsTestHTTP { _ in HTTPResponse(statusCode: 200) },
            sessionStore: InMemorySessionStore(),
            store: store
        )
        let env = AppEnvironment(repository: repo)

        // Custom scheme item link (widget & Safari extension)
        try env.handleIncomingURL(#require(URL(string: "toilethacker://item/51147543")))
        #expect(env.deepLinkedStoryID == 51_147_543)

        // Custom scheme user profile link
        try env.handleIncomingURL(#require(URL(string: "toilethacker://user/pg")))
        #expect(env.presentedUsername == "pg")

        // Custom scheme feed link
        try env.handleIncomingURL(#require(URL(string: "toilethacker://feed/ask")))
        #expect(env.deepLinkedFeed == .ask)

        // Raw news.ycombinator.com URLs
        #expect(
            try HNURLUtilities
                .parseDeepLink(from: #require(URL(string: "https://news.ycombinator.com/item?id=123")))
                == .item(123)
        )
        #expect(
            try HNURLUtilities
                .parseDeepLink(from: #require(URL(string: "https://news.ycombinator.com/user?id=dang")))
                == .user("dang")
        )
        #expect(
            try HNURLUtilities
                .parseDeepLink(from: #require(URL(string: "https://news.ycombinator.com/newest")))
                == .feed(.new)
        )
        #expect(
            try HNURLUtilities.parseDeepLink(
                from: #require(
                    URL(string: "toilethacker://open?url=https%3A%2F%2Fnews.ycombinator.com%2Fshow")
                )
            ) == .feed(.show)
        )
    }

    @Test func syncSettingsToiCloudRoundTripsThroughSQLite() async throws {
        let store = try SQLiteStore(path: ":memory:")
        var settings = AppSettings()
        settings.syncSettingsToiCloud = false
        try await store.saveSettings(settings)

        let loaded = await store.loadSettings()
        #expect(loaded.syncSettingsToiCloud == false)

        // Legacy payloads missing the new key default to true
        let legacyJSON = Data("{}".utf8)
        let decodedLegacy = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        #expect(decodedLegacy.syncSettingsToiCloud == true)
    }

    @Test func bootstrapRestoresSettingsFromiCloudOnFreshInstall() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let repo = HNRepository(
            http: SettingsTestHTTP { _ in HTTPResponse(statusCode: 200) },
            sessionStore: InMemorySessionStore(),
            store: store
        )

        final class InMemoryBacking: CloudKeyValueBacking, @unchecked Sendable {
            private let lock = NSLock()
            private var values: [String: Data] = [:]

            func data(forKey key: String) -> Data? {
                lock.lock()
                defer { lock.unlock() }
                return values[key]
            }

            func set(_ data: Data?, forKey key: String) {
                lock.lock()
                defer { lock.unlock() }
                values[key] = data
            }

            @discardableResult
            func synchronize() -> Bool { true }
        }

        let backing = InMemoryBacking()
        let cloudSync = CloudSettingsSync(backing: backing)

        var cloudSettings = AppSettings()
        cloudSettings.theme = .oledBlack
        cloudSettings.accent = .emerald
        cloudSettings.font = .mono
        cloudSettings.defaultFeed = .best
        let cloudDate = Date(timeIntervalSince1970: 1_760_000_500)
        cloudSync.push(cloudSettings, updatedAt: cloudDate)

        let env = AppEnvironment(repository: repo, cloudSync: cloudSync)
        await env.bootstrap()

        #expect(env.settings == cloudSettings)
        #expect(env.lastCloudSyncDate == cloudDate)

        let persisted = try #require(await store.loadSavedSettingsRecord())
        #expect(persisted.settings == cloudSettings)
        #expect(abs(persisted.updatedAt.timeIntervalSince1970 - cloudDate.timeIntervalSince1970) < 0.001)
    }

    @Test func importBackupDataRestoresSettings() async throws {
        let sourceStore = try SQLiteStore(path: ":memory:")
        var saved = AppSettings()
        saved.theme = .paper
        saved.accent = .cobalt
        saved.rowPaddingPoints = 16
        try await sourceStore.saveSettings(saved)

        let backupData = try await sourceStore.exportBackupJSON()

        let targetStore = try SQLiteStore(path: ":memory:")
        let targetRepo = HNRepository(
            http: SettingsTestHTTP { _ in HTTPResponse(statusCode: 200) },
            sessionStore: InMemorySessionStore(),
            store: targetStore
        )
        let targetEnv = AppEnvironment(repository: targetRepo)

        let succeeded = await targetEnv.importBackupData(backupData)
        #expect(succeeded == true)
        #expect(targetEnv.settings == saved)
        #expect(targetEnv.toast?.text == "Settings restored from backup")
    }

    @Test func separateLightDarkThemePairingAndThemeAccentOverride() throws {
        var settings = AppSettings()
        settings.appearanceMode = .system
        settings.lightThemeID = "catppuccin-latte"
        settings.darkThemeID = "dracula"
        settings.useThemeAccent = true

        let lightPalette = ThemePalette.resolve(settings: settings, systemColorScheme: .light)
        let darkPalette = ThemePalette.resolve(settings: settings, systemColorScheme: .dark)

        let latte = try #require(ThemeCatalog.byID["catppuccin-latte"])
        let dracula = try #require(ThemeCatalog.byID["dracula"])

        #expect(lightPalette.isDark == false)
        #expect(lightPalette.background.toHexRGB() == latte.light.background)
        #expect(lightPalette.accent.toHexRGB() == latte.light.accent)

        #expect(darkPalette.isDark == true)
        #expect(darkPalette.background.toHexRGB() == dracula.dark.background)
        #expect(darkPalette.accent.toHexRGB() == dracula.dark.accent)

        // Overriding accent disables theme's signature accent cleanly
        settings.useThemeAccent = false
        settings.accent = .emerald
        let overridden = ThemePalette.resolve(settings: settings, systemColorScheme: .dark)
        #expect(overridden.background.toHexRGB() == dracula.dark.background)
        #expect(overridden.accent.toHexRGB() == ThemePalette.accentColor(for: .emerald).toHexRGB())

        // Forced mode ignores system color scheme
        settings.appearanceMode = .light
        #expect(settings.resolvedPreferredColorScheme == .light)
        let forcedLight = ThemePalette.resolve(settings: settings, systemColorScheme: .dark)
        #expect(forcedLight.isDark == false)
        #expect(forcedLight.background.toHexRGB() == latte.light.background)
    }

    @Test func legacyThemeModeMigratesToLightDarkPairing() throws {
        let oledJSON = Data(#"{"theme":"oledBlack"}"#.utf8)
        let oledSettings = try JSONDecoder().decode(AppSettings.self, from: oledJSON)
        #expect(oledSettings.appearanceMode == .dark)
        #expect(oledSettings.darkThemeID == "oled-black")
        #expect(oledSettings.resolvedPreferredColorScheme == .dark)

        let paperJSON = Data(#"{"theme":"paper"}"#.utf8)
        let paperSettings = try JSONDecoder().decode(AppSettings.self, from: paperJSON)
        #expect(paperSettings.appearanceMode == .light)
        #expect(paperSettings.lightThemeID == "paper")
        #expect(paperSettings.resolvedPreferredColorScheme == .light)
    }
}
