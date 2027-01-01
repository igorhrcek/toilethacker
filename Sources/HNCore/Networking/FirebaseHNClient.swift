import Foundation

/// High-performance client for the official Hacker News Firebase API (`hacker-news.firebaseio.com/v0`).
/// Supports bounded concurrent batching so loading 30–50 stories saturates HTTP/2 multiplexing cleanly.
public actor FirebaseHNClient {
    private static let baseURL = "https://hacker-news.firebaseio.com/v0"
    private let http: HTTPClientProtocol
    private let decoder: JSONDecoder

    public init(http: HTTPClientProtocol) {
        self.http = http
        decoder = JSONDecoder()
    }

    public func fetchStoryIDs(for feed: HNFeed) async throws -> [Int] {
        guard let path = feed.firebasePath else {
            throw HNError.invalidURL("Feed \(feed.rawValue) is not backed by Firebase")
        }
        guard let url = URL(string: "\(Self.baseURL)/\(path).json") else {
            throw HNError.invalidURL(path)
        }
        let response = try await http.send(HTTPRequest(url: url))
        guard (200 ..< 300).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
        do {
            return try decoder.decode([Int].self, from: response.data)
        } catch {
            throw HNError.decodingFailure(error.localizedDescription)
        }
    }

    public func fetchItem(
        id: Int,
        timeoutInterval: TimeInterval? = nil,
        priority: Float? = nil
    ) async throws -> HNItem? {
        guard let url = URL(string: "\(Self.baseURL)/item/\(id).json") else {
            throw HNError.invalidURL("\(id)")
        }
        let response = try await http.send(HTTPRequest(
            url: url,
            timeoutInterval: timeoutInterval,
            priority: priority
        ))
        guard (200 ..< 300).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
        if response.data == Data("null".utf8) || response.data.isEmpty {
            return nil
        }
        do {
            let dto = try decoder.decode(FirebaseItemDTO.self, from: response.data)
            return dto.toDomain()
        } catch {
            throw HNError.decodingFailure("Item \(id): \(error.localizedDescription)")
        }
    }

    /// Fetches multiple items concurrently with bounded parallelism while preserving exact input order.
    public func fetchItems(
        ids: [Int],
        maxConcurrency: Int = 16,
        timeoutInterval: TimeInterval? = nil,
        priority: Float? = nil
    ) async -> [HNItem] {
        guard !ids.isEmpty else { return [] }
        let concurrency = max(1, min(maxConcurrency, ids.count))
        let http = http

        return await withTaskGroup(of: (Int, HNItem?).self, returning: [HNItem].self) { group in
            var results = [HNItem?](repeating: nil, count: ids.count)
            var nextIndex = 0

            func enqueue(_ index: Int) {
                let id = ids[index]
                group.addTask {
                    guard let url = URL(string: "\(Self.baseURL)/item/\(id).json") else {
                        return (index, nil)
                    }
                    do {
                        let response = try await http.send(HTTPRequest(
                            url: url,
                            timeoutInterval: timeoutInterval,
                            priority: priority
                        ))
                        guard (200 ..< 300).contains(response.statusCode),
                              response.data != Data("null".utf8),
                              !response.data.isEmpty
                        else {
                            return (index, nil)
                        }
                        let dto = try JSONDecoder().decode(FirebaseItemDTO.self, from: response.data)
                        return (index, dto.toDomain())
                    } catch {
                        return (index, nil)
                    }
                }
            }

            while nextIndex < concurrency {
                enqueue(nextIndex)
                nextIndex += 1
            }

            for await (idx, item) in group {
                results[idx] = item
                if nextIndex < ids.count {
                    enqueue(nextIndex)
                    nextIndex += 1
                }
            }

            return results.compactMap(\.self)
        }
    }

    /// Fast recursive Firebase fetcher for small threads (`<= maxComments`) using already-warm connections.
    /// Fetches root story metadata and known top-level `kids` concurrently in RTT #1, then walks remaining
    /// levels breadth-first in parallel. Returns `nil` if the thread grows past `maxComments` or `maxDepth`.
    public func fetchSmallThreadTree(
        story: HNItem,
        maxComments: Int = 25,
        maxDepth: Int = 8,
        priority: Float? = 1.0,
        timeoutInterval: TimeInterval? = 4.0
    ) async -> HNItem? {
        guard !Task.isCancelled, story.descendants <= maxComments,
              story.kids.count <= maxComments else { return nil }

        let initialKids = story.kids
        async let freshStoryTask: HNItem? = try? await fetchItem(
            id: story.id,
            timeoutInterval: timeoutInterval,
            priority: priority
        )
        async let initialKidsTask: [HNItem] = initialKids.isEmpty
            ? []
            : await fetchItems(
                ids: initialKids,
                maxConcurrency: 12,
                timeoutInterval: timeoutInterval,
                priority: priority
            )

        let freshStory = await freshStoryTask ?? story
        let initialFetched = await initialKidsTask
        guard !Task.isCancelled else { return nil }

        if freshStory.descendants > maxComments || freshStory.kids.count > maxComments {
            return nil
        }

        var itemsByID: [Int: HNItem] = [:]
        itemsByID.reserveCapacity(min(maxComments, max(freshStory.descendants, initialFetched.count)))
        for item in initialFetched {
            itemsByID[item.id] = item
        }

        var discoveredIDs = Set(initialKids)
        var pendingIDs: [Int] = []
        for kidID in freshStory.kids where discoveredIDs.insert(kidID).inserted {
            pendingIDs.append(kidID)
        }
        if discoveredIDs.count > maxComments {
            return nil
        }

        // Gather level-2 kids from items already returned in RTT #1.
        for item in initialFetched {
            for childID in item.kids where discoveredIDs.insert(childID).inserted {
                pendingIDs.append(childID)
            }
        }
        if discoveredIDs.count > maxComments {
            return nil
        }

        var depth = 1
        while !pendingIDs.isEmpty {
            guard !Task.isCancelled else { return nil }
            depth += 1
            if depth > maxDepth || discoveredIDs.count > maxComments {
                return nil
            }
            let batch = pendingIDs
            pendingIDs = []
            let fetched = await fetchItems(
                ids: batch,
                maxConcurrency: 12,
                timeoutInterval: timeoutInterval,
                priority: priority
            )
            for item in fetched {
                itemsByID[item.id] = item
                for childID in item.kids where discoveredIDs.insert(childID).inserted {
                    pendingIDs.append(childID)
                }
            }
            if discoveredIDs.count > maxComments {
                return nil
            }
        }

        let storyID = freshStory.id
        func buildNode(id: Int, parentID: Int, currentDepth: Int) -> HNItem? {
            guard currentDepth <= maxDepth, let item = itemsByID[id] else { return nil }
            let children = item.kids.compactMap { childID in
                buildNode(id: childID, parentID: item.id, currentDepth: currentDepth + 1)
            }
            return HNItem(
                id: item.id,
                kind: item.kind == .unknown ? .comment : item.kind,
                author: item.author,
                time: item.time,
                title: item.title,
                text: item.text,
                url: item.url,
                score: item.score,
                descendants: item.descendants,
                parentID: item.parentID ?? parentID,
                storyID: storyID,
                kids: item.kids,
                isDeleted: item.isDeleted,
                isDead: item.isDead,
                children: children
            )
        }

        let rootComments = freshStory.kids.compactMap { kidID in
            buildNode(id: kidID, parentID: storyID, currentDepth: 1)
        }

        return HNItem(
            id: freshStory.id,
            kind: freshStory.kind == .unknown ? story.kind : freshStory.kind,
            author: freshStory.author ?? story.author,
            time: freshStory.time,
            title: freshStory.title ?? story.title,
            text: freshStory.text ?? story.text,
            url: freshStory.url ?? story.url,
            score: max(freshStory.score, story.score),
            descendants: max(freshStory.descendants, story.descendants),
            parentID: freshStory.parentID ?? story.parentID,
            storyID: storyID,
            kids: freshStory.kids,
            isDeleted: freshStory.isDeleted,
            isDead: freshStory.isDead,
            children: rootComments
        )
    }

    public func fetchUser(username: String) async throws -> HNUser {
        let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        guard let url = URL(string: "\(Self.baseURL)/user/\(encoded).json") else {
            throw HNError.invalidURL(username)
        }
        let response = try await http.send(HTTPRequest(url: url))
        guard (200 ..< 300).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
        if response.data == Data("null".utf8) {
            throw HNError.actionRejected("User '\(username)' was not found.")
        }
        do {
            let dto = try decoder.decode(FirebaseUserDTO.self, from: response.data)
            return HNUser(
                id: dto.id,
                created: Date(timeIntervalSince1970: TimeInterval(dto.created)),
                karma: dto.karma,
                about: dto.about,
                submitted: dto.submitted ?? []
            )
        } catch {
            throw HNError.decodingFailure(error.localizedDescription)
        }
    }
}

// MARK: - DTOs

private struct FirebaseItemDTO: Decodable {
    let id: Int
    let type: String?
    let by: String?
    let time: Int?
    let title: String?
    let text: String?
    let url: String?
    let score: Int?
    let descendants: Int?
    let parent: Int?
    let kids: [Int]?
    let deleted: Bool?
    let dead: Bool?

    func toDomain() -> HNItem {
        HNItem(
            id: id,
            kind: HNItem.Kind(rawValue: type ?? "unknown") ?? .unknown,
            author: by,
            time: Date(timeIntervalSince1970: TimeInterval(time ?? 0)),
            title: title,
            text: text,
            url: url.flatMap(URL.init(string:)),
            score: score ?? 0,
            descendants: descendants ?? 0,
            parentID: parent,
            storyID: nil,
            kids: kids ?? [],
            isDeleted: deleted ?? false,
            isDead: dead ?? false,
            children: []
        )
    }
}

private struct FirebaseUserDTO: Decodable {
    let id: String
    let created: Int
    let karma: Int
    let about: String?
    let submitted: [Int]?
}
