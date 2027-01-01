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

    public func fetchItem(id: Int) async throws -> HNItem? {
        guard let url = URL(string: "\(Self.baseURL)/item/\(id).json") else {
            throw HNError.invalidURL("\(id)")
        }
        let response = try await http.send(HTTPRequest(url: url))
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
    public func fetchItems(ids: [Int], maxConcurrency: Int = 16) async -> [HNItem] {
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
                        let response = try await http.send(HTTPRequest(url: url))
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
