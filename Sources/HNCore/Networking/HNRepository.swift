import Foundation

/// High-performance Hacker News repository orchestrating:
/// - L1 in-memory cache + L2 SQLite WAL persistence (0ms cold start)
/// - Concurrent batched Firebase feeds, HN web-only feeds, and Algolia special feeds
/// - Hybrid Algolia + Firebase thread loader (100ms full tree + exact HN live ranking & brand-new comments)
/// - Full authenticated account actions (Sign In, Sign Up, Post, Comment, Edit, Delete, Vote, Favorite, Hide,
/// Flag)
public actor HNRepository {
    public nonisolated let firebase: FirebaseHNClient
    public nonisolated let algolia: AlgoliaHNClient
    public nonisolated let web: HNWebClient
    public nonisolated let store: SQLiteStore

    // L1 in-memory caches
    private var feedIDCache: [HNFeed: [Int]] = [:]
    private var itemMemoryCache: [Int: HNItem] = [:]
    private var threadMemoryCache: [Int: (item: HNItem, fetchedAt: Date)] = [:]

    public init(
        http: HTTPClientProtocol = URLSessionHTTPClient(),
        sessionStore: SessionStore,
        store: SQLiteStore
    ) {
        firebase = FirebaseHNClient(http: http)
        algolia = AlgoliaHNClient(http: http)
        web = HNWebClient(http: http, sessionStore: sessionStore)
        self.store = store
    }

    // MARK: - Feed Loading

    /// Instant cached snapshot from L2 SQLite for 0ms launch rendering.
    public func cachedFeed(for feed: HNFeed) async -> [HNItem] {
        await store.loadFeedSnapshot(for: feed) ?? []
    }

    /// Loads a page of stories for any primary or extended Hacker News feed.
    public func loadFeed(
        _ feed: HNFeed,
        page: Int = 0,
        pageSize: Int = 30,
        forceRefresh: Bool = false
    ) async throws -> (items: [HNItem], hasMore: Bool) {
        switch feed {
        case .frontYesterday:
            let items = try await algolia.fetchSpecialFeed(
                minPoints: 50,
                windowSeconds: 86400 * 2,
                page: page,
                hitsPerPage: pageSize
            )
            if page == 0 {
                try? await store.saveFeedSnapshot(items, for: feed)
            }
            return (items, items.count == pageSize)

        case .highScore100:
            let items = try await algolia.fetchSpecialFeed(
                minPoints: 100,
                windowSeconds: 86400 * 7,
                page: page,
                hitsPerPage: pageSize
            )
            if page == 0 {
                try? await store.saveFeedSnapshot(items, for: feed)
            }
            return (items, items.count == pageSize)

        case .highScore300:
            let items = try await algolia.fetchSpecialFeed(
                minPoints: 300,
                windowSeconds: 86400 * 14,
                page: page,
                hitsPerPage: pageSize
            )
            if page == 0 {
                try? await store.saveFeedSnapshot(items, for: feed)
            }
            return (items, items.count == pageSize)

        case .active, .classic, .pool:
            let ids: [Int]
            if !forceRefresh, page > 0, let cached = feedIDCache[feed] {
                ids = cached
            } else {
                let webPath = feed.webPath ?? "active"
                ids = try await web.fetchWebFeedStoryIDs(path: webPath)
                feedIDCache[feed] = ids
            }
            return try await fetchSlice(ids: ids, feed: feed, page: page, pageSize: pageSize)

        case .top, .best, .new, .ask, .show, .jobs:
            let ids: [Int]
            if !forceRefresh, page > 0, let cached = feedIDCache[feed] {
                ids = cached
            } else {
                ids = try await firebase.fetchStoryIDs(for: feed)
                feedIDCache[feed] = ids
            }
            return try await fetchSlice(ids: ids, feed: feed, page: page, pageSize: pageSize)
        }
    }

    private func fetchSlice(
        ids: [Int],
        feed: HNFeed,
        page: Int,
        pageSize: Int
    ) async throws -> (items: [HNItem], hasMore: Bool) {
        let start = page * pageSize
        guard start < ids.count else { return ([], false) }
        let end = min(ids.count, start + pageSize)
        let slice = Array(ids[start ..< end])
        let items = await firebase.fetchItems(ids: slice, maxConcurrency: 16)
        for item in items {
            itemMemoryCache[item.id] = item
        }
        if page == 0, !items.isEmpty {
            try? await store.saveFeedSnapshot(items, for: feed)
        }
        return (items, end < ids.count)
    }

    // MARK: - Hybrid Ultra-Fast Thread Loader

    /// Returns an immediately available cached thread from L1 memory or L2 SQLite (if any).
    public func cachedThread(itemID: Int) async -> HNItem? {
        if let mem = threadMemoryCache[itemID] {
            return mem.item
        }
        if let disk = await store.loadThread(itemID: itemID) {
            threadMemoryCache[itemID] = (disk.item, disk.updatedAt)
            return disk.item
        }
        return nil
    }

    /// Loads a full story + comment tree using a hybrid parallel strategy:
    /// 1. HN Web `/item?id=:id` fetches exact HN live comment ranking AND preserves `[flagged]` / `[deleted]`
    ///    comments with all nested replies beneath them.
    /// 2. Algolia `/items/:id` provides a fast fallback and supplemental pages for paginated mega-threads.
    /// 3. Firebase `/item/:id.json` provides exact live story metadata, score, and comment counts.
    public func loadThread(itemID: Int, forceRefresh: Bool = false) async throws -> HNItem {
        if !forceRefresh,
           let cached = threadMemoryCache[itemID],
           Date().timeIntervalSince(cached.fetchedAt) < 20
        {
            return cached.item
        }

        async let webTask: (comments: [HNItem], hasMorePages: Bool)? =
            try? await web.fetchWebThreadComments(itemID: itemID)
        async let algoliaTask: HNItem? = try? await algolia.fetchThread(itemID: itemID)
        async let firebaseTask: HNItem? = try? await firebase.fetchItem(id: itemID)

        let webResult = await webTask
        let algoliaItem = await algoliaTask
        let firebaseItem = await firebaseTask

        let merged: HNItem
        if let webResult, !webResult.comments.isEmpty, let base = firebaseItem ?? algoliaItem {
            var comments = webResult.comments
            if webResult.hasMorePages, let algoliaItem {
                let existingRootIDs = Set(comments.map(\.id))
                for extraRoot in algoliaItem.children where !existingRootIDs.contains(extraRoot.id) {
                    comments.append(extraRoot)
                }
            }
            let fb = firebaseItem
            let alg = algoliaItem
            merged = HNItem(
                id: base.id,
                kind: (fb?.kind != nil && fb?.kind != .unknown) ? fb!.kind : (alg?.kind ?? base.kind),
                author: fb?.author ?? alg?.author ?? base.author,
                time: fb?.time ?? alg?.time ?? base.time,
                title: fb?.title ?? alg?.title ?? base.title,
                text: fb?.text ?? alg?.text ?? base.text,
                url: fb?.url ?? alg?.url ?? base.url,
                score: max(fb?.score ?? 0, alg?.score ?? 0),
                descendants: max(fb?.descendants ?? 0, alg?.descendants ?? 0),
                parentID: fb?.parentID ?? alg?.parentID,
                storyID: alg?.storyID ?? base.storyID,
                kids: (fb?.kids.isEmpty == false) ? fb!.kids : (alg?.kids ?? []),
                isDeleted: fb?.isDeleted ?? false,
                isDead: fb?.isDead ?? false,
                children: comments
            )
        } else if let algoliaItem, let firebaseItem {
            merged = await mergeAlgoliaAndFirebase(algolia: algoliaItem, firebase: firebaseItem)
        } else if let algoliaItem {
            merged = algoliaItem
        } else if let firebaseItem {
            // Fallback: fetch first level of comments from Firebase if Algolia is unavailable.
            let topKids = await firebase.fetchItems(
                ids: Array(firebaseItem.kids.prefix(40)),
                maxConcurrency: 16
            )
            var copy = firebaseItem
            copy.children = topKids
            merged = copy
        } else {
            throw HNError.itemNotFound(itemID)
        }

        threadMemoryCache[itemID] = (merged, Date())
        try? await store.saveThread(merged)
        return merged
    }

    private func mergeAlgoliaAndFirebase(algolia: HNItem, firebase: HNItem) async -> HNItem {
        var byID: [Int: HNItem] = [:]
        byID.reserveCapacity(algolia.children.count)
        for child in algolia.children {
            byID[child.id] = child
        }

        // Fetch any brand-new top-level comments from Firebase not yet indexed by Algolia (limit 15).
        let missingIDs = firebase.kids.filter { byID[$0] == nil }.prefix(15)
        if !missingIDs.isEmpty {
            let freshKids = await self.firebase.fetchItems(ids: Array(missingIDs), maxConcurrency: 8)
            for kid in freshKids {
                byID[kid.id] = kid
            }
        }

        // Reorder top-level comments to match HN's live ranking (`firebase.kids`).
        var orderedChildren: [HNItem] = []
        orderedChildren.reserveCapacity(byID.count)
        var used: Set<Int> = []

        for kidID in firebase.kids {
            if let child = byID[kidID] {
                orderedChildren.append(child)
                used.insert(kidID)
            }
        }
        // Append any remaining Algolia children (rare edge case).
        for child in algolia.children where !used.contains(child.id) {
            orderedChildren.append(child)
        }

        return HNItem(
            id: firebase.id,
            kind: firebase.kind != .unknown ? firebase.kind : algolia.kind,
            author: firebase.author ?? algolia.author,
            time: firebase.time,
            title: firebase.title ?? algolia.title,
            text: firebase.text ?? algolia.text,
            url: firebase.url ?? algolia.url,
            score: max(firebase.score, algolia.score),
            descendants: max(firebase.descendants, algolia.descendants),
            parentID: firebase.parentID ?? algolia.parentID,
            storyID: algolia.storyID,
            kids: firebase.kids.isEmpty ? algolia.kids : firebase.kids,
            isDeleted: firebase.isDeleted,
            isDead: firebase.isDead,
            children: orderedChildren
        )
    }

    /// Background-prefetches top stories' comment trees for instant tap-to-open.
    public func prefetchThreads(for items: [HNItem], maxCount: Int = 5) async {
        let candidates = items.prefix(maxCount)
            .filter { $0.descendants > 0 && threadMemoryCache[$0.id] == nil }
        for item in candidates {
            if Task.isCancelled { break }
            _ = try? await loadThread(itemID: item.id, forceRefresh: false)
        }
    }

    // MARK: - Search & Users

    public func search(_ query: HNSearchQuery) async throws -> HNSearchResultPage {
        let result = try await algolia.search(query)
        let trimmed = query.rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, query.page == 0 {
            try? await store.recordSearchQuery(trimmed)
        }
        return result
    }

    public func fetchUser(username: String) async throws -> HNUser {
        try await firebase.fetchUser(username: username)
    }

    public func fetchItems(ids: [Int]) async -> [HNItem] {
        await firebase.fetchItems(ids: ids, maxConcurrency: 12)
    }

    /// User profile activity lists (matching Hacker News's full profile sections).
    public enum UserActivityKind: String, CaseIterable, Sendable, Identifiable, Hashable {
        case submissions
        case comments
        case favoriteStories
        case favoriteComments
        case upvotedStories
        case upvotedComments
        case hidden

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .submissions: "Submissions"
            case .comments: "Comment Threads"
            case .favoriteStories: "Favorite Stories"
            case .favoriteComments: "Favorite Comments"
            case .upvotedStories: "Upvoted Stories"
            case .upvotedComments: "Upvoted Comments"
            case .hidden: "Hidden"
            }
        }

        public var systemImage: String {
            switch self {
            case .submissions: "text.alignleft"
            case .comments: "bubble.left.and.bubble.right"
            case .favoriteStories: "star.fill"
            case .favoriteComments: "star.bubble.fill"
            case .upvotedStories: "arrow.up.circle.fill"
            case .upvotedComments: "arrow.up.message.fill"
            case .hidden: "eye.slash.fill"
            }
        }

        /// Whether this list is only visible for the currently signed-in account.
        public var requiresOwnAccount: Bool {
            switch self {
            case .upvotedStories, .upvotedComments, .hidden: true
            case .submissions, .comments, .favoriteStories, .favoriteComments: false
            }
        }
    }

    public func fetchUserFavorites(username: String) async throws -> [HNItem] {
        try await fetchUserActivity(username: username, kind: .favoriteStories)
    }

    public func fetchUserActivity(
        username: String,
        kind: UserActivityKind,
        limit: Int = 40
    ) async throws -> [HNItem] {
        switch kind {
        case .submissions:
            let ids = try await web.fetchWebFeedStoryIDs(
                path: "submitted",
                queryItems: [URLQueryItem(name: "id", value: username)]
            )
            return await firebase.fetchItems(ids: Array(ids.prefix(limit)), maxConcurrency: 12)

        case .comments:
            let ids = try await web.fetchWebFeedStoryIDs(
                path: "threads",
                queryItems: [URLQueryItem(name: "id", value: username)]
            )
            let fetched = await firebase.fetchItems(ids: Array(ids.prefix(limit)), maxConcurrency: 12)
            return fetched.filter { $0.kind == .comment }

        case .favoriteStories:
            let ids = try await web.fetchWebFeedStoryIDs(
                path: "favorites",
                queryItems: [URLQueryItem(name: "id", value: username)]
            )
            return await firebase.fetchItems(ids: Array(ids.prefix(limit)), maxConcurrency: 12)

        case .favoriteComments:
            let ids = try await web.fetchWebFeedStoryIDs(
                path: "favorites",
                queryItems: [
                    URLQueryItem(name: "id", value: username),
                    URLQueryItem(name: "comments", value: "t"),
                ]
            )
            return await firebase.fetchItems(ids: Array(ids.prefix(limit)), maxConcurrency: 12)

        case .upvotedStories:
            let ids = try await web.fetchWebFeedStoryIDs(
                path: "upvoted",
                queryItems: [URLQueryItem(name: "id", value: username)]
            )
            return await firebase.fetchItems(ids: Array(ids.prefix(limit)), maxConcurrency: 12)

        case .upvotedComments:
            let ids = try await web.fetchWebFeedStoryIDs(
                path: "upvoted",
                queryItems: [
                    URLQueryItem(name: "id", value: username),
                    URLQueryItem(name: "comments", value: "t"),
                ]
            )
            return await firebase.fetchItems(ids: Array(ids.prefix(limit)), maxConcurrency: 12)

        case .hidden:
            let ids = try await web.fetchWebFeedStoryIDs(path: "hidden")
            return await firebase.fetchItems(ids: Array(ids.prefix(limit)), maxConcurrency: 12)
        }
    }

    // MARK: - Authenticated Actions

    public func currentSession() async -> HNSession? {
        await web.currentSession()
    }

    public func signIn(username: String, password: String) async throws -> HNSession {
        try await web.signIn(username: username, password: password)
    }

    public func signUp(username: String, password: String) async throws -> HNSession {
        try await web.signUp(username: username, password: password)
    }

    public func signOut() async throws {
        try await web.signOut()
    }

    @discardableResult
    public func submitStory(title: String, urlString: String?, text: String?) async throws -> Int? {
        try await web.submitStory(title: title, urlString: urlString, text: text)
    }

    public func postComment(parentID: Int, text: String) async throws {
        try await web.postComment(parentID: parentID, text: text)
        threadMemoryCache.removeValue(forKey: parentID)
    }

    public func editItem(itemID: Int, newText: String) async throws {
        try await web.editItem(itemID: itemID, newText: newText)
    }

    public func deleteItem(itemID: Int) async throws {
        try await web.deleteItem(itemID: itemID)
    }

    public func vote(itemID: Int, upvote: Bool) async throws {
        try await web.vote(itemID: itemID, direction: upvote ? .up : .unvote)
        try? await store.setItemFlag("upvoted", itemID: itemID, enabled: upvote)
    }

    public func setFavorite(itemID: Int, favorite: Bool) async throws {
        try await web.setFavorite(itemID: itemID, favorite: favorite)
    }

    public func setHidden(itemID: Int, hidden: Bool) async throws {
        try await web.setHidden(itemID: itemID, hidden: hidden)
        try? await store.setItemFlag("hidden", itemID: itemID, enabled: hidden)
    }

    public func flagItem(itemID: Int) async throws {
        try await web.flagItem(itemID: itemID)
    }

    public func clearCache() async throws {
        feedIDCache.removeAll()
        itemMemoryCache.removeAll()
        threadMemoryCache.removeAll()
        try await store.clearTransientCache()
    }
}
