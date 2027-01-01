import Foundation

/// A single pre-flattened, pre-parsed row in a Hacker News comment thread.
/// Designed for 120fps lazy virtualized scrolling (`LazyVStack` / `List`) without recursive view trees.
public struct FlatCommentRow: Identifiable, Sendable, Equatable {
    public let id: Int
    public let item: HNItem
    public let depth: Int
    public let parentID: Int?
    public let rootID: Int
    /// Total number of descendants beneath this comment.
    public let descendantCount: Int
    /// Pre-parsed structured HTML blocks (computed off the main thread).
    public let blocks: [RichTextBlock]
    /// Pre-extracted plain text for instant in-thread search.
    public let searchableText: String
    /// Whether this comment was authored by the original poster of the story.
    public let isOP: Bool
    /// Whether this comment appeared after the user's previous visit to this thread.
    public let isNewSinceLastVisit: Bool

    public init(
        id: Int,
        item: HNItem,
        depth: Int,
        parentID: Int?,
        rootID: Int,
        descendantCount: Int,
        blocks: [RichTextBlock],
        searchableText: String,
        isOP: Bool,
        isNewSinceLastVisit: Bool
    ) {
        self.id = id
        self.item = item
        self.depth = depth
        self.parentID = parentID
        self.rootID = rootID
        self.descendantCount = descendantCount
        self.blocks = blocks
        self.searchableText = searchableText
        self.isOP = isOP
        self.isNewSinceLastVisit = isNewSinceLastVisit
    }
}

/// A visible element in the flattened discussion list: either a comment row or an inline
/// Apollo-style "N more replies" expander when deeper levels are hidden by default.
public enum ThreadDisplayRow: Identifiable, Sendable, Equatable {
    case comment(FlatCommentRow)
    case loadMoreReplies(parentID: Int, depth: Int, hiddenCount: Int)

    public var id: String {
        switch self {
        case let .comment(row): "c-\(row.id)"
        case let .loadMoreReplies(parentID, _, _): "more-\(parentID)"
        }
    }
}

/// High-performance comment tree engine supporting:
/// - Single-pass tree flattening & off-main-thread HTML parsing
/// - Instant subtree collapse/expand & configurable default reply depth gating
/// - Next/Previous root comment navigation
/// - Ancestor chain lookup ("Peek Parent / Root")
/// - In-thread search with match navigation
public struct CommentTreeEngine: Sendable, Equatable {
    public let allRows: [FlatCommentRow]
    public private(set) var collapsedIDs: Set<Int>
    public private(set) var depthCollapsedParentIDs: Set<Int>

    private let indexByID: [Int: Int]

    public init(
        story: HNItem,
        previouslySeenIDs: Set<Int>? = nil,
        collapsedIDs: Set<Int> = [],
        defaultMaxDepth: Int? = nil,
        preservedDepthCollapsedParentIDs: Set<Int>? = nil
    ) {
        let opAuthor = story.author?.lowercased()
        var flattened: [FlatCommentRow] = []
        flattened.reserveCapacity(max(story.descendants, story.children.count))

        func visit(_ node: HNItem, depth: Int, parentID: Int?, rootID: Int) -> Int {
            // Skip completely blank deleted/dead leaf comments with no children.
            let hasContent = !(node.isDeleted || node.isDead) && (node.text?.isEmpty == false)
            if !hasContent, node.children.isEmpty {
                return 0
            }

            let rowIndex = flattened.count
            let html = node.text ?? (node.isDeleted ? "[deleted]" : "[flagged]")
            let blocks = HNHTMLParser.parse(html)
            let plain = HNHTMLParser.plainText(from: blocks)
            let isOP = opAuthor != nil && node.author?.lowercased() == opAuthor
            let isNew = previouslySeenIDs.map { !$0.contains(node.id) } ?? false

            // Insert placeholder row; update descendantCount after visiting children.
            flattened.append(FlatCommentRow(
                id: node.id,
                item: node,
                depth: depth,
                parentID: parentID,
                rootID: rootID,
                descendantCount: 0,
                blocks: blocks,
                searchableText: "\(node.author ?? "") \(plain)".lowercased(),
                isOP: isOP,
                isNewSinceLastVisit: isNew
            ))

            var descendants = 0
            for child in node.children {
                descendants += visit(child, depth: depth + 1, parentID: node.id, rootID: rootID)
            }

            if descendants > 0 {
                let row = flattened[rowIndex]
                flattened[rowIndex] = FlatCommentRow(
                    id: row.id,
                    item: row.item,
                    depth: row.depth,
                    parentID: row.parentID,
                    rootID: row.rootID,
                    descendantCount: descendants,
                    blocks: row.blocks,
                    searchableText: row.searchableText,
                    isOP: row.isOP,
                    isNewSinceLastVisit: row.isNewSinceLastVisit
                )
            }
            return 1 + descendants
        }

        for topComment in story.children {
            _ = visit(topComment, depth: 0, parentID: nil, rootID: topComment.id)
        }

        allRows = flattened
        self.collapsedIDs = collapsedIDs

        if let preservedDepthCollapsedParentIDs {
            depthCollapsedParentIDs = preservedDepthCollapsedParentIDs
        } else if let defaultMaxDepth {
            depthCollapsedParentIDs = Set(
                flattened
                    .filter { $0.depth == defaultMaxDepth && $0.descendantCount > 0 }
                    .map(\.id)
            )
        } else {
            depthCollapsedParentIDs = []
        }

        var map: [Int: Int] = [:]
        map.reserveCapacity(flattened.count)
        for (idx, row) in flattened.enumerated() {
            map[row.id] = idx
        }
        indexByID = map
    }

    /// All comment IDs currently in the tree (useful for persisting "seen" snapshots).
    public var allCommentIDs: Set<Int> {
        Set(allRows.map(\.id))
    }

    /// Number of comments marked as new since the previous visit.
    public var newCommentCount: Int {
        allRows.reduce(0) { $0 + ($1.isNewSinceLastVisit ? 1 : 0) }
    }

    /// Computes currently visible display rows (including inline "N more replies" expanders) in O(N).
    public var visibleDisplayRows: [ThreadDisplayRow] {
        guard !collapsedIDs.isEmpty || !depthCollapsedParentIDs.isEmpty else {
            return allRows.map { .comment($0) }
        }
        var result: [ThreadDisplayRow] = []
        result.reserveCapacity(allRows.count)

        var skipDepth: Int?
        for row in allRows {
            if let limit = skipDepth {
                if row.depth > limit {
                    continue
                } else {
                    skipDepth = nil
                }
            }
            result.append(.comment(row))
            if collapsedIDs.contains(row.id) {
                skipDepth = row.depth
            } else if depthCollapsedParentIDs.contains(row.id), row.descendantCount > 0 {
                result.append(
                    .loadMoreReplies(
                        parentID: row.id,
                        depth: row.depth + 1,
                        hiddenCount: row.descendantCount
                    )
                )
                skipDepth = row.depth
            }
        }
        return result
    }

    /// Computes currently visible comment rows respecting all collapsed & depth-gated subtrees in O(N).
    public var visibleRows: [FlatCommentRow] {
        guard !collapsedIDs.isEmpty || !depthCollapsedParentIDs.isEmpty else { return allRows }
        return visibleDisplayRows.compactMap { item in
            if case let .comment(row) = item { return row }
            return nil
        }
    }

    public mutating func revealHiddenReplies(under parentID: Int) {
        depthCollapsedParentIDs.remove(parentID)
    }

    public mutating func applyDefaultDepthLimit(_ maxDepth: Int?) {
        if let maxDepth {
            depthCollapsedParentIDs = Set(
                allRows
                    .filter { $0.depth == maxDepth && $0.descendantCount > 0 }
                    .map(\.id)
            )
        } else {
            depthCollapsedParentIDs.removeAll()
        }
    }

    public func isCollapsed(_ id: Int) -> Bool {
        collapsedIDs.contains(id)
    }

    public mutating func toggleCollapse(_ id: Int) {
        if collapsedIDs.contains(id) {
            collapsedIDs.remove(id)
        } else {
            collapsedIDs.insert(id)
        }
    }

    public mutating func collapseAllRoots() {
        for row in allRows where row.depth == 0 {
            collapsedIDs.insert(row.id)
        }
    }

    /// Collapses the top-level root comment containing `id` and returns that root ID ("Collapse to Top").
    @discardableResult
    public mutating func collapseToTop(for id: Int) -> Int? {
        guard let idx = indexByID[id] else { return nil }
        let rootID = allRows[idx].rootID
        collapsedIDs.insert(rootID)
        return rootID
    }

    public mutating func expandAll() {
        collapsedIDs.removeAll()
        depthCollapsedParentIDs.removeAll()
    }

    /// Expands all ancestors of a given comment ID so it is guaranteed visible (e.g. for search jumps).
    public mutating func expandAncestors(of id: Int) {
        for ancestor in ancestors(of: id) {
            collapsedIDs.remove(ancestor.id)
            depthCollapsedParentIDs.remove(ancestor.id)
        }
    }

    /// Returns the chain of ancestor comments from the root down to the direct parent of `id`.
    public func ancestors(of id: Int) -> [FlatCommentRow] {
        guard let startIndex = indexByID[id] else { return [] }
        var chain: [FlatCommentRow] = []
        var currentParentID = allRows[startIndex].parentID
        while let pid = currentParentID, let pIdx = indexByID[pid] {
            let parentRow = allRows[pIdx]
            chain.append(parentRow)
            currentParentID = parentRow.parentID
        }
        return chain.reversed()
    }

    /// Returns the ID of the next top-level (depth 0) comment after `currentVisibleID`.
    public func nextRootID(after currentVisibleID: Int?) -> Int? {
        let rows = visibleRows
        guard !rows.isEmpty else { return nil }
        guard let currentVisibleID,
              let idx = rows.firstIndex(where: { $0.id == currentVisibleID })
        else {
            return rows.first(where: { $0.depth == 0 })?.id
        }
        for i in (idx + 1) ..< rows.count where rows[i].depth == 0 {
            return rows[i].id
        }
        return nil
    }

    /// Returns the ID of the previous top-level (depth 0) comment before `currentVisibleID`.
    public func previousRootID(before currentVisibleID: Int?) -> Int? {
        let rows = visibleRows
        guard !rows.isEmpty,
              let currentVisibleID,
              let idx = rows.firstIndex(where: { $0.id == currentVisibleID })
        else {
            return nil
        }
        // If inside a nested branch, jump to its own root first; if already at a root, jump to previous root.
        let current = rows[idx]
        if current.depth > 0 {
            return current.rootID
        }
        var i = idx - 1
        while i >= 0 {
            if rows[i].depth == 0 {
                return rows[i].id
            }
            i -= 1
        }
        return nil
    }

    /// Returns matching comment IDs in display order for in-thread search.
    public func searchMatches(query: String) -> [Int] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return [] }
        return allRows.compactMap { row in
            row.searchableText.contains(needle) ? row.id : nil
        }
    }
}
