import Foundation
import HNCore
import Observation

/// Manages debounced Algolia search with inline syntax chips, pagination, and persisted recent queries.
@MainActor
@Observable
public final class SearchViewModel {
    public var queryText = ""
    public var kind: HNSearchQuery.KindFilter = .story
    public var sort: HNSearchQuery.SortOrder = .relevance
    public var timeRange: HNSearchQuery.TimeRange = .allTime

    public var results: [HNItem] = []
    public var recentQueries: [String] = []
    public var totalHits: Int = 0
    public var isSearching = false
    public var hasMore = false
    public var errorMessage: String?

    private var currentPage = 0
    private var debounceTask: Task<Void, Never>?

    public init() {}

    public func loadHistory(using env: AppEnvironment) async {
        recentQueries = await env.repository.store.loadSearchHistory(limit: 12)
    }

    public func clearHistory(using env: AppEnvironment) async {
        try? await env.repository.store.clearSearchHistory()
        recentQueries = []
    }

    public func scheduleSearch(using env: AppEnvironment) {
        debounceTask?.cancel()
        let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            totalHits = 0
            errorMessage = nil
            isSearching = false
            return
        }

        debounceTask = Task {
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            await executeSearch(page: 0, using: env)
        }
    }

    public func submitImmediate(using env: AppEnvironment) async {
        debounceTask?.cancel()
        await executeSearch(page: 0, using: env)
    }

    public func loadMore(using env: AppEnvironment) async {
        guard !isSearching, hasMore else { return }
        await executeSearch(page: currentPage + 1, using: env)
    }

    private func executeSearch(page: Int, using env: AppEnvironment) async {
        let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSearching = true
        errorMessage = nil

        let query = HNSearchQuery(
            rawText: trimmed,
            kind: kind,
            sort: sort,
            timeRange: timeRange,
            page: page
        )

        do {
            let response = try await env.repository.search(query)
            if page == 0 {
                results = response.items
                env.recordSearchExecuted()
            } else {
                let existing = Set(results.map(\.id))
                results.append(contentsOf: response.items.filter { !existing.contains($0.id) })
            }
            currentPage = response.page
            totalHits = response.totalHits
            hasMore = (response.page + 1) < response.totalPages
            recentQueries = await env.repository.store.loadSearchHistory(limit: 12)
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }
}
