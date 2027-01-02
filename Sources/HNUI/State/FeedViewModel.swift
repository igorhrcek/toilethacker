import Foundation
import HNCore
import Observation

/// Manages feed state with 0ms cache-first launch, clean filtering, mindful pagination,
/// background thread prefetching, and early lookahead article-preview preloading.
@MainActor
@Observable
public final class FeedViewModel {
    public var selectedFeed: HNFeed
    public var rawItems: [HNItem] = []
    public var isLoading = false
    public var isLoadingMore = false
    public var hasMore = true
    public var errorMessage: String?

    private var currentPage = 0
    private var needsDeferredRefresh = false
    private var prefetchTask: Task<Void, Never>?
    private var previewPrefetchTask: Task<Void, Never>?
    private var lastPreviewAnchorIndex = -1
    private let pageSize = 30
    private let previewCache: ArticlePreviewImageCache

    public static let fullStyleLookaheadCount = 20
    public static let fullStyleConservativeLookaheadCount = 12
    public static let standardStyleLookaheadCount = 6

    public init(
        initialFeed: HNFeed = .top,
        previewCache: ArticlePreviewImageCache = .shared
    ) {
        selectedFeed = initialFeed
        self.previewCache = previewCache
    }

    public func filtered(using env: AppEnvironment) -> FilterResult {
        ContentFilterEngine.filter(
            items: rawItems,
            settings: env.settings,
            readIDs: env.readIDs,
            hiddenIDs: env.hiddenIDs
        )
    }

    /// Computes prioritized article URLs to preload starting from `startIndex`, looking ahead
    /// up to 20 stories in Full Story Style so images are decoded before rows enter the viewport.
    public static func previewLookaheadURLs(
        from items: [HNItem],
        startingAt startIndex: Int,
        layoutStyle: AppSettings.StoryLayoutStyle,
        prefetchPolicy: AppSettings.PrefetchPolicy
    ) -> [URL] {
        guard !items.isEmpty else { return [] }

        let lookaheadCount: Int
        switch layoutStyle {
        case .compact:
            return []
        case .standard:
            guard prefetchPolicy != .off else { return [] }
            lookaheadCount = standardStyleLookaheadCount
        case .full:
            lookaheadCount = prefetchPolicy == .off
                ? fullStyleConservativeLookaheadCount
                : fullStyleLookaheadCount
        }

        let clampedStart = max(0, min(startIndex, items.count - 1))
        let forwardEnd = min(items.count, clampedStart + lookaheadCount)
        var urls: [URL] = []
        urls.reserveCapacity(lookaheadCount + 2)

        for idx in clampedStart ..< forwardEnd {
            if let url = items[idx].url {
                urls.append(url)
            }
        }

        // Warm 2 stories just behind the anchor as lower-priority tail for reverse scroll stability.
        if layoutStyle == .full, clampedStart > 0 {
            let backStart = max(0, clampedStart - 2)
            for idx in stride(from: clampedStart - 1, through: backStart, by: -1) {
                if let url = items[idx].url {
                    urls.append(url)
                }
            }
        }

        return urls
    }

    /// Loads cached feed instantly (0ms), then refreshes from network in the background.
    /// Defers background network refresh when a deep-linked story sheet is opening at cold launch.
    public func loadInitial(using env: AppEnvironment) async {
        selectedFeed = env.settings.defaultFeed
        if env.deepLinkedStoryID != nil {
            let cached = await env.repository.cachedFeed(for: selectedFeed)
            if !cached.isEmpty {
                rawItems = cached
            }
            needsDeferredRefresh = true
            return
        }
        await switchFeed(to: selectedFeed, using: env)
    }

    public func runDeferredRefreshIfNeeded(using env: AppEnvironment) async {
        guard needsDeferredRefresh else { return }
        needsDeferredRefresh = false
        let visible = filtered(using: env).visible
        if !visible.isEmpty {
            schedulePreviewPreload(
                for: visible,
                startingAt: 0,
                using: env,
                forceRestart: true
            )
        }
        await refresh(using: env, forceRefresh: true)
    }

    public func switchFeed(to feed: HNFeed, using env: AppEnvironment) async {
        needsDeferredRefresh = false
        prefetchTask?.cancel()
        previewPrefetchTask?.cancel()
        lastPreviewAnchorIndex = -1
        selectedFeed = feed
        currentPage = 0
        errorMessage = nil

        // 0ms perceived launch: show cached snapshot immediately if available.
        let cached = await env.repository.cachedFeed(for: feed)
        if !cached.isEmpty {
            rawItems = cached
            let visible = filtered(using: env).visible
            schedulePreviewPreload(
                for: visible.isEmpty ? cached : visible,
                startingAt: 0,
                using: env,
                forceRestart: true
            )
        }

        await refresh(using: env, forceRefresh: true)
    }

    public func refresh(using env: AppEnvironment, forceRefresh: Bool = true) async {
        if rawItems.isEmpty {
            isLoading = true
        }
        errorMessage = nil
        currentPage = 0

        do {
            let result = try await env.repository.loadFeed(
                selectedFeed,
                page: 0,
                pageSize: pageSize,
                forceRefresh: forceRefresh
            )
            rawItems = result.items
            hasMore = result.hasMore
            schedulePrefetchIfEnabled(items: result.items, env: env)
            let visible = filtered(using: env).visible
            schedulePreviewPreload(
                for: visible.isEmpty ? result.items : visible,
                startingAt: 0,
                using: env,
                forceRestart: true
            )
        } catch {
            if rawItems.isEmpty {
                errorMessage = error.localizedDescription
            } else {
                env.showToast(error.localizedDescription, systemImage: "wifi.slash", style: .error)
            }
        }
        isLoading = false
    }

    public func loadMore(using env: AppEnvironment) async {
        guard !isLoadingMore, !isLoading, hasMore else { return }
        isLoadingMore = true
        let nextPage = currentPage + 1

        do {
            let result = try await env.repository.loadFeed(
                selectedFeed,
                page: nextPage,
                pageSize: pageSize,
                forceRefresh: false
            )
            let existingIDs = Set(rawItems.map(\.id))
            let newItems = result.items.filter { !existingIDs.contains($0.id) }
            rawItems.append(contentsOf: newItems)
            currentPage = nextPage
            hasMore = result.hasMore && !newItems.isEmpty
            if !newItems.isEmpty {
                schedulePreviewPreload(
                    for: newItems,
                    startingAt: 0,
                    using: env,
                    forceRestart: false
                )
            }
        } catch {
            env.showToast(error.localizedDescription, systemImage: "exclamationmark.triangle", style: .error)
        }
        isLoadingMore = false
    }

    /// Invoked as rows enter the viewport to slide the 20-story preview lookahead window forward.
    public func noteItemAppeared(at index: Int, in visibleItems: [HNItem], using env: AppEnvironment) {
        guard env.settings.storyLayoutStyle != .compact,
              lastPreviewAnchorIndex < 0 || abs(index - lastPreviewAnchorIndex) >= 3 else { return }
        schedulePreviewPreload(
            for: visibleItems,
            startingAt: index,
            using: env,
            forceRestart: true
        )
    }

    /// Re-warms preview images for the current feed (for example after switching Story Style to Full).
    public func preloadVisibleWindow(using env: AppEnvironment) {
        let visible = filtered(using: env).visible
        schedulePreviewPreload(
            for: visible,
            startingAt: max(0, lastPreviewAnchorIndex),
            using: env,
            forceRestart: true
        )
    }

    private func schedulePreviewPreload(
        for items: [HNItem],
        startingAt startIndex: Int,
        using env: AppEnvironment,
        forceRestart: Bool
    ) {
        let urls = Self.previewLookaheadURLs(
            from: items,
            startingAt: startIndex,
            layoutStyle: env.settings.storyLayoutStyle,
            prefetchPolicy: env.settings.prefetchPolicy
        )
        guard !urls.isEmpty else {
            if forceRestart {
                previewPrefetchTask?.cancel()
                previewPrefetchTask = nil
            }
            return
        }

        // Skip scheduling if every URL in the window is already resolved (image or negative cache).
        let uncachedURLs = urls.filter { url in
            if case .pending = previewCache.cachedState(for: url) {
                return true
            }
            return false
        }
        guard !uncachedURLs.isEmpty else {
            lastPreviewAnchorIndex = startIndex
            return
        }

        lastPreviewAnchorIndex = startIndex
        let cache = previewCache
        let maxConcurrent = env.settings.storyLayoutStyle == .full ? 5 : 3

        if forceRestart {
            previewPrefetchTask?.cancel()
            previewPrefetchTask = Task.detached(priority: .utility) {
                await cache.preload(urls: uncachedURLs, maxConcurrent: maxConcurrent)
            }
        } else {
            let previousTask = previewPrefetchTask
            previewPrefetchTask = Task.detached(priority: .utility) {
                await previousTask?.value
                guard !Task.isCancelled else { return }
                await cache.preload(urls: uncachedURLs, maxConcurrent: maxConcurrent)
            }
        }
    }

    private func schedulePrefetchIfEnabled(items: [HNItem], env: AppEnvironment) {
        prefetchTask?.cancel()
        guard env.settings.prefetchPolicy != .off else { return }
        let repo = env.repository
        prefetchTask = Task.detached(priority: .utility) {
            await repo.prefetchThreads(for: items, maxCount: 4)
        }
    }
}
