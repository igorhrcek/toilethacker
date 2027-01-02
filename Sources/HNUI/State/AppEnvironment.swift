import Foundation
import HNCore
import Observation
import SwiftUI

/// Lightweight toast banner displayed for optimistic actions and errors.
public struct ToastMessage: Identifiable, Equatable, Sendable {
    public enum Style: Sendable, Equatable {
        case info
        case success
        case error
    }

    public let id = UUID()
    public let text: String
    public let systemImage: String
    public let style: Style

    public init(_ text: String, systemImage: String = "checkmark.circle.fill", style: Style = .info) {
        self.text = text
        self.systemImage = systemImage
        self.style = style
    }
}

public enum AuthSheetMode: String, CaseIterable, Sendable, Identifiable {
    case signIn
    case signUp

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .signIn: "Sign In"
        case .signUp: "Create Account"
        }
    }
}

/// Root observable application state shared cleanly across all tabs and sheets.
@MainActor
@Observable
public final class AppEnvironment {
    public let repository: HNRepository
    public let cloudSync: CloudSettingsSync
    public let cloudStatsSync: CloudUsageStatsSync

    /// Settings & Theme
    public var settings: AppSettings {
        didSet {
            if settings != oldValue {
                PlatformScreenAwake.setKeepAwake(settings.keepScreenAwake)
                guard !isApplyingExternalSettings else { return }
                let copy = settings
                let now = Date()
                Task { try? await repository.store.saveSettings(copy, updatedAt: now) }
                if copy.syncSettingsToiCloud {
                    if cloudSync.push(copy, updatedAt: now) {
                        lastCloudSyncDate = now
                    }
                }
            }
        }
    }

    // iCloud sync state
    public var lastCloudSyncDate: Date?
    public var isSyncingCloud = false

    // Account state
    public var session: HNSession?
    public var currentUser: HNUser?

    // Local & synced item states
    public var readIDs: Set<Int> = []
    public var upvotedIDs: Set<Int> = []
    public var hiddenIDs: Set<Int> = []
    public var bookmarkedIDs: Set<Int> = []
    public var bookmarks: [SQLiteStore.SavedEntry] = []
    public var readHistory: [SQLiteStore.ReadHistoryEntry] = []
    public var drafts: [SQLiteStore.Draft] = []
    public var cacheBytes: Int64 = 0

    /// Gamified local & synced usage stats
    public private(set) var usageStats = UsageStats()

    // Global presentation state
    public var presentedURL: IdentifiableURL?
    public var isPresentingAuth = false
    public var authInitialMode: AuthSheetMode = .signIn
    public var presentedUsername: String?
    public var deepLinkedStoryID: Int?
    public var deepLinkedFeed: HNFeed?
    public var toast: ToastMessage?

    private var toastDismissTask: Task<Void, Never>?
    private var isApplyingExternalSettings = false
    @ObservationIgnored
    private nonisolated(unsafe) var cloudObserverTask: Task<Void, Never>?
    @ObservationIgnored private var pendingScrollPoints: Double = 0
    @ObservationIgnored private var scrollFlushTask: Task<Void, Never>?
    @ObservationIgnored private var statsPersistTask: Task<Void, Never>?
    @ObservationIgnored private var lastCloudStatsPushAt: Date = .distantPast

    public init(
        repository: HNRepository,
        initialSettings: AppSettings = AppSettings(),
        cloudSync: CloudSettingsSync = CloudSettingsSync(),
        cloudStatsSync: CloudUsageStatsSync = CloudUsageStatsSync()
    ) {
        self.repository = repository
        self.cloudSync = cloudSync
        self.cloudStatsSync = cloudStatsSync
        settings = initialSettings
    }

    deinit {
        cloudObserverTask?.cancel()
    }

    /// Loads persisted settings, session, bookmarks, read IDs, flags, and drafts on app startup.
    public func bootstrap() async {
        let store = repository.store
        async let loadedRecord = store.loadSavedSettingsRecord()
        async let loadedStatsRecord = store.loadSavedUsageStatsRecord()
        async let loadedSession = repository.currentSession()
        async let loadedRead = store.loadReadItemIDs()
        async let loadedUpvoted = store.loadItemIDs(withFlag: "upvoted")
        async let loadedHidden = store.loadItemIDs(withFlag: "hidden")
        async let loadedBookmarks = store.loadBookmarks()
        async let loadedHistory = store.loadReadHistory(limit: 100)
        async let loadedDrafts = store.loadAllDrafts()
        async let loadedDisk = store.approximateDiskUsageBytes()

        let localRecord = await loadedRecord
        let localStatsRecord = await loadedStatsRecord
        isApplyingExternalSettings = true
        settings = localRecord?.settings ?? AppSettings()
        #if os(iOS)
            settings.appIcon = PlatformAppIcon.currentIcon
        #endif
        isApplyingExternalSettings = false
        PlatformScreenAwake.setKeepAwake(settings.keepScreenAwake)

        if let localStatsRecord {
            usageStats = localStatsRecord.stats
        }

        session = await loadedSession
        readIDs = await loadedRead
        upvotedIDs = await loadedUpvoted
        hiddenIDs = await loadedHidden
        bookmarks = await loadedBookmarks
        bookmarkedIDs = Set(bookmarks.map(\.item.id))
        readHistory = await loadedHistory
        drafts = await loadedDrafts
        cacheBytes = await loadedDisk

        if settings.syncSettingsToiCloud {
            await syncSettingsWithiCloud(
                showFeedback: false,
                preloadedLocalRecord: localRecord,
                preloadedLocalStats: localStatsRecord?.stats
            )
        }
        recordAppActive()
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--screenshot-demo-stats") {
                usageStats = Self.makeScreenshotDemoStats()
            }
        #endif
        startCloudChangeObserverIfNeeded()

        if let username = session?.username {
            currentUser = try? await repository.fetchUser(username: username)
        }
    }

    /// Syncs `AppSettings` and `UsageStats` with iCloud Key-Value Storage.
    public func syncSettingsWithiCloud(
        showFeedback: Bool = false,
        preloadedLocalRecord: (settings: AppSettings, updatedAt: Date)? = nil,
        preloadedLocalStats: UsageStats? = nil
    ) async {
        guard !isSyncingCloud else { return }
        isSyncingCloud = true
        defer { isSyncingCloud = false }

        let localRecord: (settings: AppSettings, updatedAt: Date)? = if let preloadedLocalRecord {
            preloadedLocalRecord
        } else {
            await repository.store.loadSavedSettingsRecord()
        }
        let cloud = cloudSync.pull()

        switch CloudSettingsSync.resolve(local: localRecord, cloud: cloud) {
        case let .applyCloud(payload):
            isApplyingExternalSettings = true
            settings = payload.settings
            isApplyingExternalSettings = false
            try? await repository.store.saveSettings(payload.settings, updatedAt: payload.updatedAt)
            lastCloudSyncDate = payload.updatedAt
            if showFeedback {
                PlatformHaptics.success(enabled: settings.hapticsEnabled)
                showToast(
                    "Settings restored from iCloud",
                    systemImage: "icloud.and.arrow.down",
                    style: .success
                )
            }
        case let .pushLocal(localSettings, updatedAt):
            let synced = cloudSync.push(localSettings, updatedAt: updatedAt)
            if synced {
                lastCloudSyncDate = updatedAt
            }
            if showFeedback {
                if synced {
                    PlatformHaptics.success(enabled: settings.hapticsEnabled)
                    showToast(
                        "Settings synced to iCloud",
                        systemImage: "icloud.and.arrow.up",
                        style: .success
                    )
                } else {
                    showToast(
                        "iCloud sync unavailable on this build - use Backup Files instead",
                        systemImage: "icloud.slash",
                        style: .info
                    )
                }
            }
        case let .upToDate(syncedAt):
            if showFeedback, localRecord == nil, cloud == nil {
                let now = Date()
                let synced = cloudSync.push(settings, updatedAt: now)
                if synced {
                    lastCloudSyncDate = now
                    try? await repository.store.saveSettings(settings, updatedAt: now)
                    PlatformHaptics.success(enabled: settings.hapticsEnabled)
                    showToast(
                        "Settings synced to iCloud",
                        systemImage: "icloud.and.arrow.up",
                        style: .success
                    )
                } else {
                    showToast(
                        "iCloud sync unavailable on this build - use Backup Files instead",
                        systemImage: "icloud.slash",
                        style: .info
                    )
                }
            } else {
                lastCloudSyncDate = syncedAt ?? lastCloudSyncDate
                if showFeedback {
                    showToast("Settings are up to date", systemImage: "checkmark.icloud", style: .success)
                }
            }
        }

        await syncUsageStatsWithiCloud(preloadedLocalStats: preloadedLocalStats)
    }

    public func syncUsageStatsWithiCloud(preloadedLocalStats: UsageStats? = nil) async {
        if pendingScrollPoints > 0 {
            usageStats.scrolledPoints += pendingScrollPoints
            pendingScrollPoints = 0
        }
        let localStats: UsageStats? = if let preloadedLocalStats {
            preloadedLocalStats
        } else if usageStats.hasAnyActivity || usageStats.resetAt != nil {
            usageStats
        } else {
            await repository.store.loadSavedUsageStatsRecord()?.stats
        }
        let cloudStats = cloudStatsSync.pull()?.stats

        switch CloudUsageStatsSync.resolve(local: localStats, cloud: cloudStats) {
        case let .applyMerged(merged, shouldPushToCloud):
            usageStats = merged
            let now = Date()
            try? await repository.store.saveUsageStats(merged, updatedAt: now)
            if shouldPushToCloud, cloudStatsSync.push(merged, updatedAt: now) {
                lastCloudStatsPushAt = now
            }
        case let .pushLocal(localOnly):
            let now = Date()
            if cloudStatsSync.push(localOnly, updatedAt: now) {
                lastCloudStatsPushAt = now
            }
        case .upToDate:
            break
        }
    }

    private func startCloudChangeObserverIfNeeded() {
        #if canImport(Darwin)
            guard cloudObserverTask == nil else { return }
            cloudObserverTask = Task { [weak self] in
                let notifications = NotificationCenter.default.notifications(
                    named: NSUbiquitousKeyValueStore.didChangeExternallyNotification
                )
                for await _ in notifications {
                    guard !Task.isCancelled, let self else { break }
                    if settings.syncSettingsToiCloud {
                        await syncSettingsWithiCloud(showFeedback: false)
                    }
                }
            }
        #endif
    }

    // MARK: - Presentation & Feedback

    public func showToast(
        _ text: String,
        systemImage: String = "checkmark.circle.fill",
        style: ToastMessage.Style = .info
    ) {
        toastDismissTask?.cancel()
        withAnimation(HNMotion.toastEnter) {
            toast = ToastMessage(text, systemImage: systemImage, style: style)
        }
        toastDismissTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(HNMotion.toastExit) {
                toast = nil
            }
        }
    }

    public func presentAuth(mode: AuthSheetMode = .signIn) {
        authInitialMode = mode
        isPresentingAuth = true
    }

    public func openArticleURL(_ url: URL) {
        usageStats.articlesOpened += 1
        usageStats.recordActivity()
        scheduleStatsPersist()

        let finalURL = settings.stripTrackingParameters ? HNURLUtilities.sanitized(url) : url
        if settings.hapticLevel == .full {
            PlatformHaptics.selection(enabled: true)
        }
        if settings.openYouTubeExternally, let host = finalURL.host?.lowercased(),
           host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com")
        {
            PlatformURLOpener.openExternally(finalURL)
            return
        }
        switch settings.linkOpenMode {
        case .externalBrowser:
            PlatformURLOpener.openExternally(finalURL)
        case .inAppSafari:
            presentedURL = IdentifiableURL(
                url: finalURL,
                entersReader: false,
                barCollapsingEnabled: settings.collapseBrowserBarOnScroll
            )
        case .inAppReader:
            presentedURL = IdentifiableURL(
                url: finalURL,
                entersReader: true,
                barCollapsingEnabled: settings.collapseBrowserBarOnScroll
            )
        }
    }

    /// Handles `toilethacker://` and `https://news.ycombinator.com/...` deep links (items, users, and feeds).
    public func handleIncomingURL(_ url: URL) {
        guard let target = HNURLUtilities.parseDeepLink(from: url) else { return }
        switch target {
        case let .item(itemID):
            deepLinkedStoryID = itemID
        case let .user(username):
            presentedUsername = username
        case let .feed(feed):
            deepLinkedFeed = feed
        }
    }

    // MARK: - Usage Stats Tracking

    /// Accumulates scroll travel points without mutating `@Observable` state per frame.
    public func addScrollDistance(points: Double) {
        guard points.isFinite, points > 0 else { return }
        pendingScrollPoints += min(points, 400)
        guard scrollFlushTask == nil else { return }
        scrollFlushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled, let self else { return }
            scrollFlushTask = nil
            flushUsageStats(syncToCloud: false)
        }
    }

    /// Flushes buffered scroll points into `usageStats`, persists to SQLite, and optionally pushes to iCloud.
    public func flushUsageStats(syncToCloud: Bool = false) {
        scrollFlushTask?.cancel()
        scrollFlushTask = nil
        statsPersistTask?.cancel()
        statsPersistTask = nil

        if pendingScrollPoints > 0 {
            usageStats.scrolledPoints += pendingScrollPoints
            pendingScrollPoints = 0
            usageStats.recordActivity()
        }

        let snapshot = usageStats
        let now = Date()
        Task {
            try? await repository.store.saveUsageStats(snapshot, updatedAt: now)
        }
        if settings.syncSettingsToiCloud,
           syncToCloud || now.timeIntervalSince(lastCloudStatsPushAt) >= 30,
           cloudStatsSync.push(snapshot, updatedAt: now)
        {
            lastCloudStatsPushAt = now
        }
    }

    public func recordAppActive() {
        let before = usageStats
        usageStats.recordActivity()
        if usageStats != before {
            scheduleStatsPersist()
        }
    }

    public func resetUsageStats() {
        scrollFlushTask?.cancel()
        scrollFlushTask = nil
        statsPersistTask?.cancel()
        statsPersistTask = nil
        pendingScrollPoints = 0

        let now = Date()
        let fresh = UsageStats(firstUsedAt: now, resetAt: now)
        usageStats = fresh
        Task {
            try? await repository.store.saveUsageStats(fresh, updatedAt: now)
        }
        if settings.syncSettingsToiCloud, cloudStatsSync.push(fresh, updatedAt: now) {
            lastCloudStatsPushAt = now
        }
        PlatformHaptics.success(enabled: settings.hapticsEnabled)
        showToast("Usage stats reset", systemImage: "arrow.counterclockwise", style: .info)
    }

    public func recordThreadOpened(commentCount: Int, maxDepth: Int) {
        usageStats.threadsOpened += 1
        if commentCount > usageStats.largestThreadComments {
            usageStats.largestThreadComments = commentCount
        }
        if maxDepth > usageStats.deepestThreadDepth {
            usageStats.deepestThreadDepth = maxDepth
        }
        usageStats.recordActivity()
        scheduleStatsPersist()
    }

    public func recordCommentsCollapsed(count: Int, skippedDescendants: Int) {
        guard count > 0 else { return }
        usageStats.commentsCollapsed += count
        usageStats.commentsSkippedByCollapse += max(0, skippedDescendants)
        usageStats.recordActivity()
        scheduleStatsPersist()
    }

    public func recordCommentPosted() {
        usageStats.commentsPosted += 1
        usageStats.recordActivity()
        scheduleStatsPersist()
    }

    public func recordStorySubmitted() {
        usageStats.storiesSubmitted += 1
        usageStats.recordActivity()
        scheduleStatsPersist()
    }

    public func recordSearchExecuted() {
        usageStats.searchesRun += 1
        usageStats.recordActivity()
        scheduleStatsPersist()
    }

    public func recordFeedRefresh() {
        usageStats.feedRefreshes += 1
        usageStats.recordActivity()
        scheduleStatsPersist()
    }

    private func scheduleStatsPersist() {
        statsPersistTask?.cancel()
        statsPersistTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            statsPersistTask = nil
            let snapshot = usageStats
            let now = Date()
            try? await repository.store.saveUsageStats(snapshot, updatedAt: now)
            if settings.syncSettingsToiCloud,
               now.timeIntervalSince(lastCloudStatsPushAt) >= 30
            {
                if cloudStatsSync.push(snapshot, updatedAt: now) {
                    lastCloudStatsPushAt = now
                }
            }
        }
    }

    // MARK: - Optimistic User Actions

    public func markRead(_ item: HNItem, seenCommentIDs: Set<Int>? = nil) {
        let isNewRead = !readIDs.contains(item.id)
        readIDs.insert(item.id)
        if isNewRead {
            usageStats.storiesRead += 1
            usageStats.recordActivity()
            scheduleStatsPersist()
        }
        Task {
            try? await repository.store.markRead(item, seenCommentIDs: seenCommentIDs)
            readHistory = await repository.store.loadReadHistory(limit: 100)
        }
    }

    public func toggleUpvote(for item: HNItem) async {
        guard session != nil else {
            PlatformHaptics.error(enabled: settings.hapticsEnabled)
            presentAuth(mode: .signIn)
            showToast("Sign in to upvote on Hacker News", systemImage: "person.crop.circle", style: .info)
            return
        }

        let willUpvote = !upvotedIDs.contains(item.id)
        PlatformHaptics.medium(enabled: settings.hapticsEnabled)

        if willUpvote {
            upvotedIDs.insert(item.id)
        } else {
            upvotedIDs.remove(item.id)
        }

        do {
            try await repository.vote(itemID: item.id, upvote: willUpvote)
            if willUpvote {
                usageStats.upvotesGiven += 1
                usageStats.recordActivity()
                scheduleStatsPersist()
            }
            showToast(
                willUpvote ? "Upvoted" : "Removed upvote",
                systemImage: "arrow.up.circle.fill",
                style: .success
            )
        } catch {
            // Rollback on failure
            if willUpvote {
                upvotedIDs.remove(item.id)
            } else {
                upvotedIDs.insert(item.id)
            }
            PlatformHaptics.error(enabled: settings.hapticsEnabled)
            showToast(error.localizedDescription, systemImage: "exclamationmark.triangle.fill", style: .error)
        }
    }

    public func toggleBookmark(for item: HNItem) {
        let willSave = !bookmarkedIDs.contains(item.id)
        PlatformHaptics.light(enabled: settings.hapticsEnabled)

        if willSave {
            bookmarkedIDs.insert(item.id)
            usageStats.bookmarksSaved += 1
            usageStats.recordActivity()
            scheduleStatsPersist()
        } else {
            bookmarkedIDs.remove(item.id)
        }

        Task {
            if willSave {
                try? await repository.store.saveBookmark(item)
            } else {
                try? await repository.store.removeBookmark(itemID: item.id)
            }
            bookmarks = await repository.store.loadBookmarks()
            bookmarkedIDs = Set(bookmarks.map(\.item.id))
            showToast(
                willSave ? "Saved to Bookmarks" : "Removed from Bookmarks",
                systemImage: willSave ? "bookmark.fill" : "bookmark.slash",
                style: .success
            )

            // Also sync to HN favorites when signed in (best-effort)
            if session != nil {
                try? await repository.setFavorite(itemID: item.id, favorite: willSave)
            }
        }
    }

    public func hideItem(_ item: HNItem) {
        let isNewlyHidden = !hiddenIDs.contains(item.id)
        hiddenIDs.insert(item.id)
        if isNewlyHidden {
            usageStats.storiesHidden += 1
            usageStats.recordActivity()
            scheduleStatsPersist()
        }
        PlatformHaptics.light(enabled: settings.hapticsEnabled)
        Task {
            try? await repository.store.setItemFlag("hidden", itemID: item.id, enabled: true)
            if session != nil {
                try? await repository.setHidden(itemID: item.id, hidden: true)
            }
        }
        showToast("Story hidden", systemImage: "eye.slash", style: .info)
    }

    public func unhideItem(_ itemID: Int) {
        hiddenIDs.remove(itemID)
        PlatformHaptics.light(enabled: settings.hapticsEnabled)
        showToast("Story restored", systemImage: "eye", style: .success)
        Task {
            try? await repository.store.setItemFlag("hidden", itemID: itemID, enabled: false)
            if session != nil {
                try? await repository.setHidden(itemID: itemID, hidden: false)
            }
        }
    }

    public func refreshDrafts() async {
        drafts = await repository.store.loadAllDrafts()
    }

    public func deleteDraft(key: String) async {
        try? await repository.store.deleteDraft(key: key)
        drafts = await repository.store.loadAllDrafts()
    }

    public func clearCache() async {
        do {
            try await repository.clearCache()
            cacheBytes = await repository.store.approximateDiskUsageBytes()
            PlatformHaptics.success(enabled: settings.hapticsEnabled)
            showToast("Cache cleared", systemImage: "trash", style: .success)
        } catch {
            showToast(error.localizedDescription, systemImage: "exclamationmark.triangle", style: .error)
        }
    }

    public func clearReadHistory() async {
        try? await repository.store.clearReadHistory()
        readIDs.removeAll()
        readHistory.removeAll()
        showToast("Reading history cleared", systemImage: "clock.arrow.circlepath", style: .info)
    }

    public func exportBackupData() async -> Data? {
        try? await repository.store.exportBackupJSON()
    }

    public func exportBackupString() async -> String? {
        guard let data = await exportBackupData() else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public func importBackupData(_ data: Data) async -> Bool {
        do {
            let parsed = try SQLiteStore.parseImportBundle(data)
            let restoredSettings = parsed.settings != nil
            if let importedSettings = parsed.settings {
                settings = importedSettings
            }
            if let importedStats = parsed.usageStats {
                let merged = UsageStats.merged(usageStats, importedStats)
                usageStats = merged
                let now = Date()
                try? await repository.store.saveUsageStats(merged, updatedAt: now)
                if settings.syncSettingsToiCloud, cloudStatsSync.push(merged, updatedAt: now) {
                    lastCloudStatsPushAt = now
                }
            }
            if !parsed.itemIDs.isEmpty {
                let fetched = await repository.fetchItems(ids: parsed.itemIDs)
                for item in fetched {
                    try? await repository.store.saveBookmark(item)
                }
                bookmarks = await repository.store.loadBookmarks()
                bookmarkedIDs = Set(bookmarks.map(\.item.id))
            }
            PlatformHaptics.success(enabled: settings.hapticsEnabled)
            let message = if restoredSettings, !parsed.itemIDs.isEmpty {
                "Restored settings and \(parsed.itemIDs.count) saved items"
            } else if restoredSettings {
                "Settings restored from backup"
            } else {
                "Imported \(parsed.itemIDs.count) saved items"
            }
            showToast(message, systemImage: "square.and.arrow.down", style: .success)
            return true
        } catch {
            PlatformHaptics.error(enabled: settings.hapticsEnabled)
            showToast(error.localizedDescription, systemImage: "exclamationmark.triangle", style: .error)
            return false
        }
    }

    public func importBackupString(_ jsonString: String) async {
        guard let data = jsonString.data(using: .utf8) else {
            showToast("Invalid text", systemImage: "exclamationmark.triangle", style: .error)
            return
        }
        await importBackupData(data)
    }

    // MARK: - Auth Lifecycle

    public func didSignIn(_ newSession: HNSession) async {
        session = newSession
        isPresentingAuth = false
        PlatformHaptics.success(enabled: settings.hapticsEnabled)
        showToast(
            "Signed in as \(newSession.username)",
            systemImage: "person.crop.circle.badge.checkmark",
            style: .success
        )
        currentUser = try? await repository.fetchUser(username: newSession.username)
    }

    public func signOut() async {
        do {
            try await repository.signOut()
            session = nil
            currentUser = nil
            showToast("Signed out", systemImage: "rectangle.portrait.and.arrow.right", style: .info)
        } catch {
            showToast(error.localizedDescription, systemImage: "exclamationmark.triangle", style: .error)
        }
    }

    #if DEBUG
        private static func makeScreenshotDemoStats() -> UsageStats {
            let today = Date()
            let dayFormatter = DateFormatter()
            dayFormatter.calendar = Calendar(identifier: .gregorian)
            dayFormatter.locale = Locale(identifier: "en_US_POSIX")
            dayFormatter.dateFormat = "yyyy-MM-dd"

            return UsageStats(
                scrolledPoints: 11_250_000,
                storiesRead: 148,
                articlesOpened: 92,
                threadsOpened: 67,
                commentsCollapsed: 234,
                commentsSkippedByCollapse: 718,
                upvotesGiven: 54,
                commentsPosted: 19,
                storiesSubmitted: 3,
                bookmarksSaved: 26,
                searchesRun: 31,
                storiesHidden: 12,
                deepestThreadDepth: 11,
                largestThreadComments: 428,
                feedRefreshes: 89,
                sessionsCount: 24,
                lateNightSessions: 5,
                firstUsedAt: Calendar.current.date(byAdding: .day, value: -30, to: today) ?? today,
                lastActiveDay: dayFormatter.string(from: today),
                currentStreakDays: 7,
                longestStreakDays: 14,
                totalActiveDays: 19,
                lastSessionStartedAt: today
            )
        }
    #endif
}
