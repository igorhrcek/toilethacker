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
    private var inFlightPrefetch: [Int: Task<HNItem?, Never>] = [:]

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

    // MARK: - Fastest-First Racing & Progressive Thread Loader

    private enum SmallRaceResult: Sendable {
        case firebaseTree(HNItem?)
        case algolia(HNItem?)
    }

    private enum GeneralRaceResult: Sendable {
        case web((comments: [HNItem], hasMorePages: Bool)?)
        case algolia(HNItem?)
        case firebase(HNItem?)
        case firebaseSmallTree(HNItem?)
    }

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

    /// Streams progressive thread updates for instant first-comment paint and fast background reconciliation:
    /// 1. Yields L1/L2 cached snapshots immediately (0ms). If L1 is <45s fresh, finishes immediately.
    /// 2. Zero-comment stories confirm in 1 Firebase RTT (~150ms).
    /// 3. Small threads (1-20 comments) race warm-connection recursive Firebase vs Algolia.
    /// 4. Medium/large threads race cookie-free HN Web, Algolia, and Firebase, yielding whichever arrives
    ///    first and cancelling redundant slow origins (e.g. cancelling Algolia when single-page Web wins).
    /// 5. Persists to SQLite asynchronously so disk writes never delay UI paint.
    public nonisolated func loadThreadStream(
        itemID: Int,
        knownStory: HNItem? = nil,
        forceRefresh: Bool = false
    ) -> AsyncThrowingStream<HNItem, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.runThreadStream(
                        itemID: itemID,
                        knownStory: knownStory,
                        forceRefresh: forceRefresh,
                        yield: { item in
                            continuation.yield(item)
                        }
                    )
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// Loads a full story + comment tree, returning the final reconciled `HNItem`.
    public func loadThread(
        itemID: Int,
        knownStory: HNItem? = nil,
        forceRefresh: Bool = false
    ) async throws -> HNItem {
        var latest: HNItem?
        for try await update in loadThreadStream(
            itemID: itemID,
            knownStory: knownStory,
            forceRefresh: forceRefresh
        ) {
            latest = update
        }
        guard let latest else {
            throw HNError.itemNotFound(itemID)
        }
        return latest
    }

    private func cacheAndPersistThread(_ item: HNItem) {
        threadMemoryCache[item.id] = (item, Date())
        let store = store
        Task {
            try? await store.saveThread(item)
        }
    }

    private struct CachedThreadEntry: Sendable {
        let item: HNItem
        let fetchedAt: Date
        let fromMemory: Bool
    }

    private func cachedThreadEntry(itemID: Int) async -> CachedThreadEntry? {
        if let mem = threadMemoryCache[itemID] {
            return CachedThreadEntry(item: mem.item, fetchedAt: mem.fetchedAt, fromMemory: true)
        }
        if let disk = await store.loadThread(itemID: itemID) {
            threadMemoryCache[itemID] = (disk.item, disk.updatedAt)
            return CachedThreadEntry(item: disk.item, fetchedAt: disk.updatedAt, fromMemory: false)
        }
        return nil
    }

    private func runThreadStream(
        itemID: Int,
        knownStory: HNItem?,
        forceRefresh: Bool,
        yield: @Sendable (HNItem) -> Void
    ) async throws {
        var didYieldAny = false
        var lastYielded: HNItem?

        func emit(_ item: HNItem) {
            if lastYielded != item {
                lastYielded = item
                didYieldAny = true
                yield(item)
            }
        }

        // 1. Cache stage (0ms L1 / ~1ms L2 SQLite)
        if !forceRefresh {
            if let entry = await cachedThreadEntry(itemID: itemID) {
                emit(entry.item)
                if entry.fromMemory, Date().timeIntervalSince(entry.fetchedAt) < 45 {
                    return
                }
            } else if let inflight = inFlightPrefetch[itemID], let prefetched = await inflight.value {
                emit(prefetched)
                return
            }
        }

        guard !Task.isCancelled else { return }

        // 2. Zero-comment fast path (1 RTT to warm Firebase)
        if let story = knownStory, story.descendants == 0, story.kids.isEmpty,
           let fresh = try? await firebase.fetchItem(
               id: itemID,
               timeoutInterval: 3.5,
               priority: 1.0
           )
        {
            if fresh.kids.isEmpty, fresh.descendants == 0 {
                cacheAndPersistThread(fresh)
                emit(fresh)
                return
            }
            if fresh.descendants <= 20, !fresh.kids.isEmpty {
                let result = await runSmallThreadRace(
                    story: fresh,
                    emit: emit,
                    persist: cacheAndPersistThread
                )
                if result != nil { return }
            }
        }

        // 3. Small-thread fast path (1-20 comments, kids already known from feed)
        if let story = knownStory,
           story.descendants > 0,
           story.descendants <= 20,
           !story.kids.isEmpty
        {
            let result = await runSmallThreadRace(
                story: story,
                emit: emit,
                persist: cacheAndPersistThread
            )
            if result != nil { return }
        }

        // 4. General racing path (medium/large threads or deep-linked itemID with unknown story)
        let web = web
        let algolia = algolia
        let firebase = firebase

        var webResult: (comments: [HNItem], hasMorePages: Bool)?
        var webSettled = false
        var algoliaItem: HNItem?
        var algoliaSettled = false
        var firebaseItem: HNItem?
        var firebaseSettled = false
        var spawnedSmallTree = false
        var yieldedFinal = false

        await withTaskGroup(of: GeneralRaceResult.self) { group in
            group.addTask(priority: .userInitiated) {
                let res = try? await web.fetchWebThreadComments(
                    itemID: itemID,
                    timeoutInterval: 8.0,
                    priority: 1.0
                )
                return .web(res)
            }
            group.addTask(priority: .userInitiated) {
                let item = try? await algolia.fetchThread(
                    itemID: itemID,
                    timeoutInterval: 8.0,
                    priority: 1.0
                )
                return .algolia(item)
            }
            group.addTask(priority: .userInitiated) {
                let item = try? await firebase.fetchItem(
                    id: itemID,
                    timeoutInterval: 4.0,
                    priority: 0.9
                )
                return .firebase(item)
            }

            while let next = await group.next() {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }

                switch next {
                case let .web(res):
                    webSettled = true
                    webResult = res
                    if let res, !res.comments.isEmpty, let base = firebaseItem ?? algoliaItem ?? knownStory {
                        let merged = Self.buildWebMergedItem(
                            comments: res.comments,
                            hasMorePages: res.hasMorePages,
                            base: base,
                            firebase: firebaseItem,
                            algolia: algoliaItem
                        )
                        cacheAndPersistThread(merged)
                        emit(merged)
                        if !res.hasMorePages, firebaseItem != nil || knownStory != nil {
                            yieldedFinal = true
                            group.cancelAll()
                            return
                        }
                    }

                case let .algolia(item):
                    algoliaSettled = true
                    algoliaItem = item
                    if let item {
                        if let webResult, !webResult.comments.isEmpty {
                            let merged = Self.buildWebMergedItem(
                                comments: webResult.comments,
                                hasMorePages: webResult.hasMorePages,
                                base: firebaseItem ?? item,
                                firebase: firebaseItem,
                                algolia: item
                            )
                            cacheAndPersistThread(merged)
                            emit(merged)
                            if firebaseSettled || !webResult.hasMorePages {
                                yieldedFinal = true
                                group.cancelAll()
                                return
                            }
                        } else {
                            let base = firebaseItem ?? knownStory
                            let preview = Self.mergeAlgoliaMetadata(algolia: item, with: base)
                            cacheAndPersistThread(preview)
                            emit(preview)
                        }
                    }

                case let .firebase(item):
                    firebaseSettled = true
                    firebaseItem = item
                    if let item {
                        // Deep-linked zero-comment story finishes immediately.
                        if item.kids.isEmpty, item.descendants == 0 {
                            cacheAndPersistThread(item)
                            emit(item)
                            yieldedFinal = true
                            group.cancelAll()
                            return
                        }
                        // If web already arrived with single-page comments, finish immediately.
                        if let webResult, !webResult.comments.isEmpty {
                            let merged = Self.buildWebMergedItem(
                                comments: webResult.comments,
                                hasMorePages: webResult.hasMorePages,
                                base: item,
                                firebase: item,
                                algolia: algoliaItem
                            )
                            cacheAndPersistThread(merged)
                            emit(merged)
                            if !webResult.hasMorePages || algoliaSettled {
                                yieldedFinal = true
                                group.cancelAll()
                                return
                            }
                        } else {
                            // Emit the story header immediately for deep-linked stories without caching an
                            // empty tree.
                            if !didYieldAny, knownStory == nil, algoliaItem == nil {
                                emit(item)
                            }
                            if !spawnedSmallTree,
                               knownStory == nil,
                               item.descendants > 0,
                               item.descendants <= 20,
                               !item.kids.isEmpty
                            {
                                spawnedSmallTree = true
                                group.addTask(priority: .userInitiated) {
                                    let tree = await firebase.fetchSmallThreadTree(
                                        story: item,
                                        maxComments: 25,
                                        priority: 1.0,
                                        timeoutInterval: 4.0
                                    )
                                    return .firebaseSmallTree(tree)
                                }
                            }
                        }
                    }

                case let .firebaseSmallTree(tree):
                    if let tree {
                        cacheAndPersistThread(tree)
                        emit(tree)
                        yieldedFinal = true
                        group.cancelAll()
                        return
                    }
                }

                // If web settled without usable comments and Algolia already arrived, finalize cleanly.
                if webSettled,
                   webResult?.comments.isEmpty != false,
                   algoliaSettled,
                   firebaseSettled
                {
                    break
                }
            }
        }

        if yieldedFinal || Task.isCancelled {
            return
        }

        // Reconcile final best result when the race finished without an early cancel exit.
        let finalMerged: HNItem?
        if let webResult, !webResult.comments.isEmpty, let base = firebaseItem ?? algoliaItem ?? knownStory {
            finalMerged = Self.buildWebMergedItem(
                comments: webResult.comments,
                hasMorePages: webResult.hasMorePages,
                base: base,
                firebase: firebaseItem,
                algolia: algoliaItem
            )
        } else if let algoliaItem, let firebaseItem {
            finalMerged = await mergeAlgoliaAndFirebase(algolia: algoliaItem, firebase: firebaseItem)
        } else if let algoliaItem {
            finalMerged = Self.mergeAlgoliaMetadata(algolia: algoliaItem, with: knownStory)
        } else if let firebaseItem {
            let topKids = await firebase.fetchItems(
                ids: Array(firebaseItem.kids.prefix(40)),
                maxConcurrency: 16,
                timeoutInterval: 4.0,
                priority: 1.0
            )
            var copy = firebaseItem
            copy.children = topKids
            finalMerged = copy
        } else {
            finalMerged = nil
        }

        if let finalMerged {
            cacheAndPersistThread(finalMerged)
            emit(finalMerged)
        } else if !didYieldAny {
            throw HNError.itemNotFound(itemID)
        }
    }

    private func runSmallThreadRace(
        story: HNItem,
        emit: (HNItem) -> Void,
        persist: (HNItem) -> Void
    ) async -> HNItem? {
        let firebase = firebase
        let algolia = algolia

        var firebaseTree: HNItem?
        var algoliaItem: HNItem?

        await withTaskGroup(of: SmallRaceResult.self) { group in
            group.addTask(priority: .userInitiated) {
                let tree = await firebase.fetchSmallThreadTree(
                    story: story,
                    maxComments: 25,
                    priority: 1.0,
                    timeoutInterval: 4.0
                )
                return .firebaseTree(tree)
            }
            group.addTask(priority: .userInitiated) {
                let item = try? await algolia.fetchThread(
                    itemID: story.id,
                    timeoutInterval: 4.5,
                    priority: 1.0
                )
                return .algolia(item)
            }

            while let result = await group.next() {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                switch result {
                case let .firebaseTree(tree):
                    firebaseTree = tree
                    if let tree {
                        persist(tree)
                        emit(tree)
                        group.cancelAll()
                        return
                    }
                case let .algolia(item):
                    algoliaItem = item
                    if let item {
                        let merged = Self.mergeAlgoliaMetadata(algolia: item, with: story)
                        persist(merged)
                        emit(merged)
                    }
                }
            }
        }

        return firebaseTree ?? algoliaItem
    }

    private static func buildWebMergedItem(
        comments: [HNItem],
        hasMorePages: Bool,
        base: HNItem,
        firebase fb: HNItem?,
        algolia alg: HNItem?
    ) -> HNItem {
        var mergedComments = comments
        if hasMorePages, let alg {
            let existingRootIDs = Set(mergedComments.map(\.id))
            for extraRoot in alg.children where !existingRootIDs.contains(extraRoot.id) {
                mergedComments.append(extraRoot)
            }
        }
        return HNItem(
            id: base.id,
            kind: (fb?.kind != nil && fb?.kind != .unknown) ? fb!.kind : (alg?.kind ?? base.kind),
            author: fb?.author ?? alg?.author ?? base.author,
            time: fb?.time ?? alg?.time ?? base.time,
            title: fb?.title ?? alg?.title ?? base.title,
            text: fb?.text ?? alg?.text ?? base.text,
            url: fb?.url ?? alg?.url ?? base.url,
            score: max(fb?.score ?? 0, alg?.score ?? 0, base.score),
            descendants: max(fb?.descendants ?? 0, alg?.descendants ?? 0, base.descendants),
            parentID: fb?.parentID ?? alg?.parentID ?? base.parentID,
            storyID: alg?.storyID ?? base.storyID,
            kids: (fb?.kids.isEmpty == false) ? fb!
                .kids : (alg?.kids.isEmpty == false ? alg!.kids : base.kids),
            isDeleted: fb?.isDeleted ?? false,
            isDead: fb?.isDead ?? false,
            children: mergedComments
        )
    }

    private static func mergeAlgoliaMetadata(algolia: HNItem, with base: HNItem?) -> HNItem {
        guard let base else { return algolia }
        return HNItem(
            id: algolia.id,
            kind: base.kind != .unknown ? base.kind : algolia.kind,
            author: base.author ?? algolia.author,
            time: base.time,
            title: base.title ?? algolia.title,
            text: base.text ?? algolia.text,
            url: base.url ?? algolia.url,
            score: max(base.score, algolia.score),
            descendants: max(base.descendants, algolia.descendants),
            parentID: base.parentID ?? algolia.parentID,
            storyID: algolia.storyID ?? base.storyID,
            kids: base.kids.isEmpty ? algolia.kids : base.kids,
            isDeleted: base.isDeleted,
            isDead: base.isDead,
            children: algolia.children
        )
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
            let freshKids = await self.firebase.fetchItems(
                ids: Array(missingIDs),
                maxConcurrency: 8,
                timeoutInterval: 3.5,
                priority: 0.9
            )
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
    /// Uses warm Firebase for small threads and low-priority Algolia for larger threads -
    /// NEVER hits `news.ycombinator.com` to avoid triggering HN rate limits.
    public func prefetchThreads(for items: [HNItem], maxCount: Int = 5) async {
        let candidates = items.prefix(maxCount)
            .filter { $0.descendants > 0 && threadMemoryCache[$0.id] == nil && inFlightPrefetch[$0.id] == nil
            }
        for item in candidates {
            if Task.isCancelled { break }
            let itemID = item.id
            let firebase = firebase
            let algolia = algolia
            let task = Task<HNItem?, Never>(priority: .utility) {
                if item.descendants <= 15, !item.kids.isEmpty {
                    if let tree = await firebase.fetchSmallThreadTree(
                        story: item,
                        maxComments: 20,
                        priority: 0.1,
                        timeoutInterval: 4.0
                    ) {
                        return tree
                    }
                }
                if let alg = try? await algolia.fetchThread(
                    itemID: itemID,
                    timeoutInterval: 4.0,
                    priority: 0.1
                ) {
                    return Self.mergeAlgoliaMetadata(algolia: alg, with: item)
                }
                return nil
            }
            inFlightPrefetch[itemID] = task
            let fetched = await task.value
            inFlightPrefetch.removeValue(forKey: itemID)
            if let fetched {
                cacheAndPersistThread(fetched)
            }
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
