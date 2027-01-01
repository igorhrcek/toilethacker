import AppIntents
import Foundation
import WidgetKit

/// Supported Hacker News feeds for Home Screen widgets.
enum HNWidgetFeedOption: String, Sendable {
    case top
    case best
    case new
    case ask
    case show

    var widgetKind: String {
        switch self {
        case .top: "ToiletHackerTopWidget"
        case .best: "ToiletHackerBestWidget"
        case .new: "ToiletHackerNewWidget"
        case .ask: "ToiletHackerAskWidget"
        case .show: "ToiletHackerShowWidget"
        }
    }

    var displayTitle: String {
        switch self {
        case .top: "Top"
        case .best: "Best"
        case .new: "New"
        case .ask: "Ask HN"
        case .show: "Show HN"
        }
    }

    var galleryTitle: String {
        switch self {
        case .top: "Top Stories"
        case .best: "Best Stories"
        case .new: "New Stories"
        case .ask: "Ask HN"
        case .show: "Show HN"
        }
    }

    var galleryDescription: String {
        switch self {
        case .top: "Front-page Hacker News stories. Tap any story to jump right in."
        case .best: "Highest-voted stories on Hacker News."
        case .new: "The latest submissions on Hacker News."
        case .ask: "Community questions and discussions on Ask HN."
        case .show: "Projects and launches shared on Show HN."
        }
    }

    var algoliaURL: URL? {
        switch self {
        case .top:
            URL(string: "https://hn.algolia.com/api/v1/search?tags=front_page&hitsPerPage=8")
        case .best:
            URL(
                string: "https://hn.algolia.com/api/v1/search?tags=story&numericFilters=points%3E150&hitsPerPage=8"
            )
        case .new:
            URL(string: "https://hn.algolia.com/api/v1/search_by_date?tags=story&hitsPerPage=8")
        case .ask:
            URL(string: "https://hn.algolia.com/api/v1/search?tags=ask_hn&hitsPerPage=8")
        case .show:
            URL(string: "https://hn.algolia.com/api/v1/search?tags=show_hn&hitsPerPage=8")
        }
    }

    var firebasePath: String {
        switch self {
        case .top: "topstories"
        case .best: "beststories"
        case .new: "newstories"
        case .ask: "askstories"
        case .show: "showstories"
        }
    }
}

/// Interactive AppIntent wired to the widget's top-right Refresh button.
struct RefreshHNWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh Feed"
    static let description = IntentDescription("Refreshes the Toilet Hacker feed widget.")

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Lightweight, memory-lean story model for WidgetKit (keeps extension well under iOS's 30 MB limit).
struct WidgetStory: Identifiable, Codable, Sendable {
    let id: Int
    let title: String
    let domain: String
    let score: Int
    let comments: Int

    var deepLinkURL: URL {
        URL(string: "toilethacker://item/\(id)")!
    }

    static let placeholders: [WidgetStory] = [
        WidgetStory(
            id: 1,
            title: "Show HN: A calm, ultra-fast Hacker News reader for iOS",
            domain: "github.com",
            score: 482,
            comments: 148
        ),
        WidgetStory(
            id: 2,
            title: "SQLite WAL mode internals and why local-first apps feel instant",
            domain: "sqlite.org",
            score: 319,
            comments: 94
        ),
        WidgetStory(
            id: 3,
            title: "Designing low-latency mobile interfaces at 120Hz",
            domain: "webkit.org",
            score: 264,
            comments: 71
        ),
        WidgetStory(
            id: 4,
            title: "Ask HN: What tools made the biggest difference in your workflow?",
            domain: "news.ycombinator.com",
            score: 198,
            comments: 215
        ),
        WidgetStory(
            id: 5,
            title: "A tour of modern Swift concurrency and actor isolation",
            domain: "swift.org",
            score: 175,
            comments: 63
        ),
        WidgetStory(
            id: 6,
            title: "Why simple data structures beat clever abstractions in practice",
            domain: "acm.org",
            score: 152,
            comments: 49
        ),
    ]
}

/// Ultra-fast single-request Algolia fetcher with Firebase fallback and local UserDefaults caching.
/// Designed specifically for WidgetKit's tight network timeout and 30 MB memory budget.
enum HNWidgetFetcher {
    private struct AlgoliaResponse: Decodable {
        let hits: [AlgoliaHit]
    }

    private struct AlgoliaHit: Decodable {
        let objectID: String
        let title: String?
        let url: String?
        let points: Int?
        let numComments: Int?

        enum CodingKeys: String, CodingKey {
            case objectID
            case title
            case url
            case points
            case numComments = "num_comments"
        }
    }

    private struct FirebaseItemDTO: Decodable {
        let id: Int
        let title: String?
        let url: String?
        let score: Int?
        let descendants: Int?
    }

    private static func cacheKey(for feed: HNWidgetFeedOption) -> String {
        "toilethacker.widget.cache.\(feed.rawValue)"
    }

    static func cachedStories(for feed: HNWidgetFeedOption) -> [WidgetStory]? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(for: feed)),
              let stories = try? JSONDecoder().decode([WidgetStory].self, from: data),
              !stories.isEmpty
        else {
            return nil
        }
        return stories
    }

    private static func saveCache(_ stories: [WidgetStory], for feed: HNWidgetFeedOption) {
        guard !stories.isEmpty, let data = try? JSONEncoder().encode(stories) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey(for: feed))
    }

    static func fetchTopStories(for feed: HNWidgetFeedOption, count: Int = 6) async -> [WidgetStory] {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        // 1. Primary path: single ~3KB JSON request to Algolia HN API (~120ms, zero fan-out)
        if let algoliaStories = await fetchFromAlgolia(
            feed: feed,
            count: count,
            session: session
        ), !algoliaStories.isEmpty {
            saveCache(algoliaStories, for: feed)
            return algoliaStories
        }

        // 2. Fallback path: official Firebase HN API
        if let firebaseStories = await fetchFromFirebase(
            feed: feed,
            count: count,
            session: session
        ), !firebaseStories.isEmpty {
            saveCache(firebaseStories, for: feed)
            return firebaseStories
        }

        // 3. Offline fallback: last cached real stories or static preview
        return cachedStories(for: feed) ?? WidgetStory.placeholders
    }

    private static func fetchFromAlgolia(
        feed: HNWidgetFeedOption,
        count: Int,
        session: URLSession
    ) async -> [WidgetStory]? {
        guard let url = feed.algoliaURL else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
                return nil
            }
            let decoded = try JSONDecoder().decode(AlgoliaResponse.self, from: data)
            let stories: [WidgetStory] = decoded.hits.compactMap { hit in
                guard let id = Int(hit.objectID),
                      let title = hit.title?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !title.isEmpty
                else {
                    return nil
                }
                return WidgetStory(
                    id: id,
                    title: title,
                    domain: cleanDomain(from: hit.url),
                    score: hit.points ?? 0,
                    comments: hit.numComments ?? 0
                )
            }
            return Array(stories.prefix(count))
        } catch {
            return nil
        }
    }

    private static func fetchFromFirebase(
        feed: HNWidgetFeedOption,
        count: Int,
        session: URLSession
    ) async -> [WidgetStory]? {
        guard let listURL = URL(string: "https://hacker-news.firebaseio.com/v0/\(feed.firebasePath).json")
        else {
            return nil
        }
        do {
            let (listData, _) = try await session.data(from: listURL)
            let ids = try JSONDecoder().decode([Int].self, from: listData)
            let slice = Array(ids.prefix(count))

            return await withTaskGroup(of: (Int, WidgetStory?).self, returning: [WidgetStory].self) { group in
                for (index, id) in slice.enumerated() {
                    group.addTask {
                        guard let itemURL =
                            URL(string: "https://hacker-news.firebaseio.com/v0/item/\(id).json")
                        else {
                            return (index, nil)
                        }
                        do {
                            let (data, _) = try await session.data(from: itemURL)
                            let dto = try JSONDecoder().decode(FirebaseItemDTO.self, from: data)
                            guard let title = dto.title, !title.isEmpty else { return (index, nil) }
                            return (
                                index,
                                WidgetStory(
                                    id: dto.id,
                                    title: title,
                                    domain: cleanDomain(from: dto.url),
                                    score: dto.score ?? 0,
                                    comments: dto.descendants ?? 0
                                )
                            )
                        } catch {
                            return (index, nil)
                        }
                    }
                }

                var ordered = [WidgetStory?](repeating: nil, count: slice.count)
                for await (idx, story) in group {
                    ordered[idx] = story
                }
                return ordered.compactMap(\.self)
            }
        } catch {
            return nil
        }
    }

    private static func cleanDomain(from urlString: String?) -> String {
        guard let urlString, let host = URL(string: urlString)?.host?.lowercased(), !host.isEmpty else {
            return "news.ycombinator.com"
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
