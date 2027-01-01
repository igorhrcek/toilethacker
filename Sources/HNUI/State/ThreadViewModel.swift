import Foundation
import HNCore
import Observation

/// High-performance thread controller backed by `CommentTreeEngine` for flat 120fps scrolling,
/// instant collapse, next/prev root navigation, ancestor peek, in-thread search, and replies.
@MainActor
@Observable
public final class ThreadViewModel {
    public let itemID: Int
    public var story: HNItem?
    public var engine: CommentTreeEngine?
    public var visibleRows: [FlatCommentRow] = []

    public var isLoading = false
    public var isRefreshing = false
    public var errorMessage: String?

    // In-thread search
    public var isSearching = false
    public var searchQuery = "" {
        didSet { updateSearchMatches() }
    }

    public var searchMatchIDs: [Int] = []
    public var activeMatchIndex: Int = 0
    @ObservationIgnored private var activeNewCommentCursor: Int = -1

    // Active navigation / sheets
    @ObservationIgnored public var currentTopVisibleCommentID: Int?
    public var ancestorPeekRow: FlatCommentRow?
    public var selectTextRow: FlatCommentRow?
    public var replyTarget: HNItem?
    public var editTarget: HNItem?

    private var previouslySeenIDs: Set<Int>?

    public init(story: HNItem) {
        itemID = story.id
        self.story = story
    }

    public init(itemID: Int) {
        self.itemID = itemID
        story = nil
    }

    public var newCommentCount: Int {
        engine?.newCommentCount ?? 0
    }

    public func load(using env: AppEnvironment, forceRefresh: Bool = false) async {
        // Load previously seen comment IDs once so we can highlight brand-new comments since last visit.
        if previouslySeenIDs == nil {
            previouslySeenIDs = await env.repository.store.loadSeenCommentIDs(for: itemID)
        }

        // Instant paint from cache if available.
        if !forceRefresh, let cached = await env.repository.cachedThread(itemID: itemID) {
            applyLoadedStory(cached)
        }

        if engine == nil {
            isLoading = true
        } else {
            isRefreshing = true
        }
        errorMessage = nil

        do {
            let loaded = try await env.repository.loadThread(itemID: itemID, forceRefresh: forceRefresh)
            applyLoadedStory(loaded)
            if let ids = engine?.allCommentIDs {
                env.markRead(loaded, seenCommentIDs: ids)
            }
        } catch {
            if story == nil {
                errorMessage = error.localizedDescription
            } else {
                env.showToast(
                    error.localizedDescription,
                    systemImage: "exclamationmark.triangle",
                    style: .error
                )
            }
        }

        isLoading = false
        isRefreshing = false
    }

    public func toggleCollapse(_ id: Int, haptics: Bool) {
        guard var current = engine else { return }
        PlatformHaptics.selection(enabled: haptics)
        current.toggleCollapse(id)
        engine = current
        visibleRows = current.visibleRows
    }

    public func collapseAllRoots(haptics: Bool) {
        guard var current = engine else { return }
        PlatformHaptics.light(enabled: haptics)
        current.collapseAllRoots()
        engine = current
        visibleRows = current.visibleRows
    }

    @discardableResult
    public func collapseToTop(for id: Int, haptics: Bool) -> Int? {
        guard var current = engine else { return nil }
        PlatformHaptics.medium(enabled: haptics)
        let rootID = current.collapseToTop(for: id)
        engine = current
        visibleRows = current.visibleRows
        return rootID
    }

    public func expandAll(haptics: Bool) {
        guard var current = engine else { return }
        PlatformHaptics.light(enabled: haptics)
        current.expandAll()
        engine = current
        visibleRows = current.visibleRows
    }

    public func isCollapsed(_ id: Int) -> Bool {
        engine?.isCollapsed(id) ?? false
    }

    public func nextRootCommentID() -> Int? {
        engine?.nextRootID(after: currentTopVisibleCommentID)
    }

    public func previousRootCommentID() -> Int? {
        engine?.previousRootID(before: currentTopVisibleCommentID)
    }

    public func ancestors(of id: Int) -> [FlatCommentRow] {
        engine?.ancestors(of: id) ?? []
    }

    /// Steps to the next brand-new comment since the user's last visit, automatically expanding
    /// any collapsed ancestors so the comment is guaranteed to be visible for scrolling.
    public func stepNextNewComment() -> Int? {
        guard var current = engine else { return nil }
        let newIDs = current.allRows.filter(\.isNewSinceLastVisit).map(\.id)
        guard !newIDs.isEmpty else { return nil }
        activeNewCommentCursor = (activeNewCommentCursor + 1) % newIDs.count
        let targetID = newIDs[activeNewCommentCursor]
        current.expandAncestors(of: targetID)
        engine = current
        visibleRows = current.visibleRows
        return targetID
    }

    /// Expands ancestors of the current search match and returns its comment ID to scroll to.
    public func stepSearchMatch(delta: Int) -> Int? {
        guard !searchMatchIDs.isEmpty else { return nil }
        let count = searchMatchIDs.count
        activeMatchIndex = (activeMatchIndex + delta + count) % count
        let targetID = searchMatchIDs[activeMatchIndex]
        if var current = engine {
            current.expandAncestors(of: targetID)
            engine = current
            visibleRows = current.visibleRows
        }
        return targetID
    }

    public func deleteComment(_ comment: HNItem, using env: AppEnvironment) async {
        do {
            try await env.repository.deleteItem(itemID: comment.id)
            PlatformHaptics.success(enabled: env.settings.hapticsEnabled)
            env.showToast("Comment deleted", systemImage: "trash", style: .success)
            await load(using: env, forceRefresh: true)
        } catch {
            PlatformHaptics.error(enabled: env.settings.hapticsEnabled)
            env.showToast(error.localizedDescription, systemImage: "exclamationmark.triangle", style: .error)
        }
    }

    public func flagItem(_ item: HNItem, using env: AppEnvironment) async {
        do {
            try await env.repository.flagItem(itemID: item.id)
            PlatformHaptics.light(enabled: env.settings.hapticsEnabled)
            env.showToast("Flagged", systemImage: "flag.fill", style: .info)
        } catch {
            PlatformHaptics.error(enabled: env.settings.hapticsEnabled)
            env.showToast(error.localizedDescription, systemImage: "exclamationmark.triangle", style: .error)
        }
    }

    // MARK: - Private

    private func applyLoadedStory(_ loaded: HNItem) {
        let preservedCollapsed = engine?.collapsedIDs ?? []
        let built = CommentTreeEngine(
            story: loaded,
            previouslySeenIDs: previouslySeenIDs,
            collapsedIDs: preservedCollapsed
        )
        story = loaded
        engine = built
        visibleRows = built.visibleRows
        updateSearchMatches()
    }

    private func updateSearchMatches() {
        guard let engine else {
            searchMatchIDs = []
            activeMatchIndex = 0
            return
        }
        searchMatchIDs = engine.searchMatches(query: searchQuery)
        activeMatchIndex = 0
    }
}
