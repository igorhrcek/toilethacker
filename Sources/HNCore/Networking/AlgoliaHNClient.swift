import Foundation

/// Search filter options for the Algolia Hacker News API.
public struct HNSearchQuery: Sendable, Equatable {
    public enum KindFilter: String, CaseIterable, Sendable, Identifiable {
        case all
        case story
        case comment
        case askHN
        case showHN
        case poll
        case job

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .all: "All"
            case .story: "Stories"
            case .comment: "Comments"
            case .askHN: "Ask HN"
            case .showHN: "Show HN"
            case .poll: "Polls"
            case .job: "Jobs"
            }
        }

        public var systemImage: String {
            switch self {
            case .all: "square.grid.2x2"
            case .story: "doc.text"
            case .comment: "bubble.left.and.bubble.right"
            case .askHN: "questionmark.bubble"
            case .showHN: "sparkles"
            case .poll: "chart.bar"
            case .job: "briefcase"
            }
        }

        var algoliaTag: String? {
            switch self {
            case .all: nil
            case .story: "story"
            case .comment: "comment"
            case .askHN: "ask_hn"
            case .showHN: "show_hn"
            case .poll: "poll"
            case .job: "job"
            }
        }
    }

    public enum SortOrder: String, CaseIterable, Sendable, Identifiable {
        case relevance
        case date

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .relevance: "Relevance"
            case .date: "Newest"
            }
        }
    }

    public enum TimeRange: String, CaseIterable, Sendable, Identifiable {
        case allTime
        case last24Hours
        case pastWeek
        case pastMonth
        case pastYear

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .allTime: "All Time"
            case .last24Hours: "24h"
            case .pastWeek: "Week"
            case .pastMonth: "Month"
            case .pastYear: "Year"
            }
        }

        func cutoffTimestamp(now: Date = Date()) -> Int? {
            let seconds: TimeInterval
            switch self {
            case .allTime: return nil
            case .last24Hours: seconds = 86400
            case .pastWeek: seconds = 86400 * 7
            case .pastMonth: seconds = 86400 * 30
            case .pastYear: seconds = 86400 * 365
            }
            return Int(now.timeIntervalSince1970 - seconds)
        }
    }

    public var rawText: String
    public var kind: KindFilter
    public var sort: SortOrder
    public var timeRange: TimeRange
    public var author: String?
    public var minPoints: Int?
    public var page: Int
    public var hitsPerPage: Int

    public init(
        rawText: String = "",
        kind: KindFilter = .story,
        sort: SortOrder = .relevance,
        timeRange: TimeRange = .allTime,
        author: String? = nil,
        minPoints: Int? = nil,
        page: Int = 0,
        hitsPerPage: Int = 30
    ) {
        self.rawText = rawText
        self.kind = kind
        self.sort = sort
        self.timeRange = timeRange
        self.author = author
        self.minPoints = minPoints
        self.page = page
        self.hitsPerPage = hitsPerPage
    }

    /// Parses power-user inline tokens (compatible with HACK / HN Algolia syntax):
    /// `#story`, `#comment`, `#poll`, `#ask_hn`, `#show_hn`, `#job`, `@date`,
    /// `@username`, `by:username`, `#author_username`, `points>100`
    public func resolved() -> HNSearchQuery {
        var copy = self
        let tokens = rawText.split(whereSeparator: \.isWhitespace).map(String.init)
        var remaining: [String] = []
        var explicitKinds: Set<KindFilter> = []

        for token in tokens {
            let lower = token.lowercased()
            switch lower {
            case "#story", "#stories":
                explicitKinds.insert(.story)
            case "#comment", "#comments":
                explicitKinds.insert(.comment)
            case "#poll", "#polls":
                explicitKinds.insert(.poll)
            case "#ask", "#ask_hn":
                explicitKinds.insert(.askHN)
            case "#show", "#show_hn":
                explicitKinds.insert(.showHN)
            case "#job", "#jobs":
                explicitKinds.insert(.job)
            case "@date", "@new", "@newest":
                copy.sort = .date
            case "@relevance", "@popular":
                copy.sort = .relevance
            default:
                if lower.hasPrefix("by:"), token.count > 3 {
                    copy.author = String(token.dropFirst(3))
                } else if lower.hasPrefix("#author_"), token.count > 8 {
                    copy.author = String(token.dropFirst(8))
                } else if lower.hasPrefix("@"), token.count > 1 {
                    let candidate = String(token.dropFirst(1))
                    if candidate.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) {
                        copy.author = candidate
                    } else {
                        remaining.append(token)
                    }
                } else if lower.hasPrefix("points>="), let pts = Int(token.dropFirst(8)) {
                    copy.minPoints = pts
                } else if lower.hasPrefix("points>"), let pts = Int(token.dropFirst(7)) {
                    copy.minPoints = pts
                } else {
                    remaining.append(token)
                }
            }
        }

        if explicitKinds.count == 1, let only = explicitKinds.first {
            copy.kind = only
        } else if explicitKinds.count > 1 {
            copy.kind = .all
        }

        copy.rawText = remaining.joined(separator: " ")
        return copy
    }
}

public struct HNSearchResultPage: Sendable, Equatable {
    public let items: [HNItem]
    public let page: Int
    public let totalPages: Int
    public let totalHits: Int

    public init(items: [HNItem], page: Int, totalPages: Int, totalHits: Int) {
        self.items = items
        self.page = page
        self.totalPages = totalPages
        self.totalHits = totalHits
    }
}

/// High-performance client for the Algolia Hacker News API (`hn.algolia.com/api/v1`).
/// Used for instant single-request comment trees, full-text search, and score/date filtered feeds.
public actor AlgoliaHNClient {
    private static let baseURL = "https://hn.algolia.com/api/v1"
    private let http: HTTPClientProtocol
    private let decoder: JSONDecoder

    public init(http: HTTPClientProtocol) {
        self.http = http
        decoder = JSONDecoder()
    }

    /// Fetches a story and its ENTIRE comment tree in a single HTTP request (~100ms).
    public func fetchThread(
        itemID: Int,
        timeoutInterval: TimeInterval? = nil,
        priority: Float? = nil
    ) async throws -> HNItem {
        guard let url = URL(string: "\(Self.baseURL)/items/\(itemID)") else {
            throw HNError.invalidURL("\(itemID)")
        }
        let response = try await http.send(HTTPRequest(
            url: url,
            timeoutInterval: timeoutInterval,
            priority: priority
        ))
        if response.statusCode == 404 {
            throw HNError.itemNotFound(itemID)
        }
        guard (200 ..< 300).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
        do {
            let dto = try decoder.decode(AlgoliaItemDTO.self, from: response.data)
            return dto.toDomain()
        } catch {
            throw HNError.decodingFailure("Algolia item \(itemID): \(error.localizedDescription)")
        }
    }

    /// Executes an instant Algolia search query with inline syntax & filters.
    public func search(_ query: HNSearchQuery, now: Date = Date()) async throws -> HNSearchResultPage {
        let resolved = query.resolved()
        let endpoint = resolved.sort == .date ? "search_by_date" : "search"
        guard var components = URLComponents(string: "\(Self.baseURL)/\(endpoint)") else {
            throw HNError.invalidURL(endpoint)
        }

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "query", value: resolved.rawText),
            URLQueryItem(name: "page", value: String(resolved.page)),
            URLQueryItem(name: "hitsPerPage", value: String(resolved.hitsPerPage)),
        ]

        var tags: [String] = []
        if let kindTag = resolved.kind.algoliaTag {
            tags.append(kindTag)
        }
        if let author = resolved.author, !author.isEmpty {
            tags.append("author_\(author)")
        }
        if !tags.isEmpty {
            queryItems.append(URLQueryItem(name: "tags", value: tags.joined(separator: ",")))
        }

        var numericFilters: [String] = []
        if let cutoff = resolved.timeRange.cutoffTimestamp(now: now) {
            numericFilters.append("created_at_i>\(cutoff)")
        }
        if let minPoints = resolved.minPoints {
            numericFilters.append("points>=\(minPoints)")
        }
        if !numericFilters.isEmpty {
            queryItems.append(URLQueryItem(
                name: "numericFilters",
                value: numericFilters.joined(separator: ",")
            ))
        }

        components.queryItems = queryItems
        guard let url = components.url else {
            throw HNError.invalidURL(endpoint)
        }

        let response = try await http.send(HTTPRequest(url: url))
        guard (200 ..< 300).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }

        do {
            let dto = try decoder.decode(AlgoliaSearchResponseDTO.self, from: response.data)
            let items = dto.hits.compactMap { $0.toDomain() }
            return HNSearchResultPage(
                items: items,
                page: dto.page,
                totalPages: dto.nbPages,
                totalHits: dto.nbHits
            )
        } catch {
            throw HNError.decodingFailure("Algolia search: \(error.localizedDescription)")
        }
    }

    /// Fetches high-score stories or yesterday's front page stories via Algolia.
    public func fetchSpecialFeed(
        minPoints: Int,
        windowSeconds: TimeInterval,
        page: Int = 0,
        hitsPerPage: Int = 30,
        now: Date = Date()
    ) async throws -> [HNItem] {
        let cutoff = Int(now.timeIntervalSince1970 - windowSeconds)
        guard var components = URLComponents(string: "\(Self.baseURL)/search") else {
            throw HNError.invalidURL("search")
        }
        components.queryItems = [
            URLQueryItem(name: "tags", value: "story"),
            URLQueryItem(name: "numericFilters", value: "created_at_i>\(cutoff),points>=\(minPoints)"),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "hitsPerPage", value: String(hitsPerPage)),
        ]
        guard let url = components.url else { throw HNError.invalidURL("search") }
        let response = try await http.send(HTTPRequest(url: url))
        guard (200 ..< 300).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
        let dto = try decoder.decode(AlgoliaSearchResponseDTO.self, from: response.data)
        return dto.hits.compactMap { $0.toDomain() }
    }
}

// MARK: - DTOs

private struct AlgoliaItemDTO: Decodable {
    let id: Int
    let created_at_i: Int?
    let type: String?
    let author: String?
    let title: String?
    let url: String?
    let text: String?
    let points: Int?
    let parent_id: Int?
    let story_id: Int?
    let children: [AlgoliaItemDTO]?

    func toDomain() -> HNItem {
        let childItems = (children ?? []).map { $0.toDomain() }
        let countDescendants = Self.countAllComments(in: childItems)
        let isDeleted = author == nil && text == nil && title == nil
        return HNItem(
            id: id,
            kind: HNItem.Kind(rawValue: type ?? "comment") ?? .comment,
            author: author,
            time: Date(timeIntervalSince1970: TimeInterval(created_at_i ?? 0)),
            title: title,
            text: text,
            url: url.flatMap(URL.init(string:)),
            score: points ?? 0,
            descendants: countDescendants,
            parentID: parent_id,
            storyID: story_id,
            kids: childItems.map(\.id),
            isDeleted: isDeleted,
            isDead: false,
            children: childItems
        )
    }

    private static func countAllComments(in items: [HNItem]) -> Int {
        var total = 0
        for item in items {
            if !item.isDeleted, item.text != nil {
                total += 1
            }
            total += countAllComments(in: item.children)
        }
        return total
    }
}

private struct AlgoliaSearchResponseDTO: Decodable {
    let hits: [AlgoliaHitDTO]
    let page: Int
    let nbPages: Int
    let nbHits: Int
}

private struct AlgoliaHitDTO: Decodable {
    let objectID: String
    let created_at_i: Int?
    let title: String?
    let story_title: String?
    let url: String?
    let story_url: String?
    let author: String?
    let points: Int?
    let num_comments: Int?
    let comment_text: String?
    let story_text: String?
    let parent_id: Int?
    let story_id: Int?
    let _tags: [String]?

    func toDomain() -> HNItem? {
        guard let id = Int(objectID) else { return nil }
        let tags = Set(_tags ?? [])
        let kind: HNItem.Kind = if tags.contains("comment") {
            .comment
        } else if tags.contains("job") {
            .job
        } else if tags.contains("poll") {
            .poll
        } else {
            .story
        }

        let resolvedTitle = title ?? story_title
        let resolvedURL = (url ?? story_url).flatMap(URL.init(string:))
        let resolvedText = comment_text ?? story_text

        return HNItem(
            id: id,
            kind: kind,
            author: author,
            time: Date(timeIntervalSince1970: TimeInterval(created_at_i ?? 0)),
            title: resolvedTitle,
            text: resolvedText,
            url: resolvedURL,
            score: points ?? 0,
            descendants: num_comments ?? 0,
            parentID: parent_id,
            storyID: story_id
        )
    }
}
