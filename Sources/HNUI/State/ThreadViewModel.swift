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
    public var visibleDisplayRows: [ThreadDisplayRow] = []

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
    @ObservationIgnored private var hasRecordedThreadOpen = false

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
        let defaultMaxDepth = env.settings.defaultCommentDepthLimit.maxVisibleDepth
        let knownStory = story
        let targetID = itemID

        if engine == nil {
            isLoading = true
        } else {
            isRefreshing = true
        }
        errorMessage = nil

        // Load previously seen comment IDs concurrently with the streaming thread fetch.
        let existingSeen = previouslySeenIDs
        let store = env.repository.store
        async let seenTask: Set<Int>? = {
            if let existingSeen {
                return existingSeen
            }
            return await store.loadSeenCommentIDs(for: targetID)
        }()

        var sawAnyEmission = false
        var latestLoaded: HNItem?

        do {
            for try await loaded in env.repository.loadThreadStream(
                itemID: targetID,
                knownStory: knownStory,
                forceRefresh: forceRefresh
            ) {
                guard !Task.isCancelled else { break }
                if previouslySeenIDs == nil {
                    previouslySeenIDs = await seenTask
                }

                let preservedCollapsed = engine?.collapsedIDs ?? []
                let preservedDepthGates = engine?.depthCollapsedParentIDs
                let seenIDs = previouslySeenIDs

                // Build and flatten the comment tree off the main actor to avoid navigation hitches.
                let built = await Task.detached(priority: .userInitiated) {
                    CommentTreeEngine(
                        story: loaded,
                        previouslySeenIDs: seenIDs,
                        collapsedIDs: preservedCollapsed,
                        defaultMaxDepth: defaultMaxDepth,
                        preservedDepthCollapsedParentIDs: preservedDepthGates
                    )
                }.value

                guard !Task.isCancelled else { break }
                story = loaded
                syncEngine(built)
                updateSearchMatches()
                sawAnyEmission = true
                latestLoaded = loaded

                // Clear the spinner on the very first paint with comments (or a confirmed 0-comment story).
                if !built.allRows.isEmpty || (loaded.descendants == 0 && loaded.kids.isEmpty) {
                    isLoading = false
                }

                if !hasRecordedThreadOpen, !built.allRows.isEmpty || loaded.descendants == 0 {
                    hasRecordedThreadOpen = true
                    let rows = built.allRows
                    let commentCount = max(rows.count, loaded.descendants)
                    let maxDepth = rows.map { $0.depth + 1 }.max() ?? 0
                    env.recordThreadOpened(commentCount: commentCount, maxDepth: maxDepth)
                }
            }

            if sawAnyEmission, let finalStory = latestLoaded, let ids = engine?.allCommentIDs {
                env.markRead(finalStory, seenCommentIDs: ids)
            }
        } catch {
            if !sawAnyEmission, story == nil {
                errorMessage = error.localizedDescription
            } else if !sawAnyEmission {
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

    public func toggleCollapse(_ id: Int, haptics: Bool, env: AppEnvironment? = nil) {
        guard var current = engine else { return }
        let wasCollapsed = current.isCollapsed(id)
        PlatformHaptics.selection(enabled: haptics)
        current.toggleCollapse(id)
        if !wasCollapsed {
            let skipped = current.allRows.first(where: { $0.id == id })?.descendantCount ?? 0
            env?.recordCommentsCollapsed(count: 1, skippedDescendants: skipped)
        }
        syncEngine(current)
    }

    public func revealHiddenReplies(under parentID: Int, haptics: Bool) {
        guard var current = engine else { return }
        PlatformHaptics.selection(enabled: haptics)
        current.revealHiddenReplies(under: parentID)
        syncEngine(current)
    }

    public func updateDepthLimit(_ limit: AppSettings.CommentDepthLimit) {
        guard var current = engine else { return }
        current.applyDefaultDepthLimit(limit.maxVisibleDepth)
        syncEngine(current)
    }

    public func collapseAllRoots(haptics: Bool, env: AppEnvironment? = nil) {
        guard var current = engine else { return }
        let newlyCollapsedRoots = current.allRows.filter {
            $0.depth == 0 && !current.isCollapsed($0.id)
        }
        PlatformHaptics.light(enabled: haptics)
        current.collapseAllRoots()
        if !newlyCollapsedRoots.isEmpty {
            let skipped = newlyCollapsedRoots.reduce(0) { $0 + $1.descendantCount }
            env?.recordCommentsCollapsed(count: newlyCollapsedRoots.count, skippedDescendants: skipped)
        }
        syncEngine(current)
    }

    @discardableResult
    public func collapseToTop(for id: Int, haptics: Bool, env: AppEnvironment? = nil) -> Int? {
        guard var current = engine else { return nil }
        let targetRoot = current.allRows
            .first(where: { $0.id == id })
            .flatMap { row in current.allRows.first(where: { $0.id == row.rootID }) }
        let wasCollapsed = targetRoot.map { current.isCollapsed($0.id) } ?? true
        PlatformHaptics.medium(enabled: haptics)
        let rootID = current.collapseToTop(for: id)
        if !wasCollapsed, let targetRoot {
            env?.recordCommentsCollapsed(count: 1, skippedDescendants: targetRoot.descendantCount)
        }
        syncEngine(current)
        return rootID
    }

    public func expandAll(haptics: Bool) {
        guard var current = engine else { return }
        PlatformHaptics.light(enabled: haptics)
        current.expandAll()
        syncEngine(current)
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
        syncEngine(current)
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
            syncEngine(current)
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

    private func syncEngine(_ updated: CommentTreeEngine) {
        engine = updated
        visibleDisplayRows = updated.visibleDisplayRows
        visibleRows = updated.visibleRows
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
