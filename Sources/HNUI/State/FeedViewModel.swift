import Foundation
import HNCore
import Observation

/// Manages feed state with 0ms cache-first launch, clean filtering, mindful pagination, and background
/// prefetching.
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
    private var prefetchTask: Task<Void, Never>?
    private let pageSize = 30

    public init(initialFeed: HNFeed = .top) {
        selectedFeed = initialFeed
    }

    public func filtered(using env: AppEnvironment) -> FilterResult {
        ContentFilterEngine.filter(
            items: rawItems,
            settings: env.settings,
            readIDs: env.readIDs,
            hiddenIDs: env.hiddenIDs
        )
    }

    /// Loads cached feed instantly (0ms), then refreshes from network in the background.
    public func loadInitial(using env: AppEnvironment) async {
        selectedFeed = env.settings.defaultFeed
        await switchFeed(to: selectedFeed, using: env)
    }

    public func switchFeed(to feed: HNFeed, using env: AppEnvironment) async {
        prefetchTask?.cancel()
        selectedFeed = feed
        currentPage = 0
        errorMessage = nil

        // 0ms perceived launch: show cached snapshot immediately if available.
        let cached = await env.repository.cachedFeed(for: feed)
        if !cached.isEmpty {
            rawItems = cached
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
        } catch {
            env.showToast(error.localizedDescription, systemImage: "exclamationmark.triangle", style: .error)
        }
        isLoadingMore = false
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
