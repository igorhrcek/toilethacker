import Foundation

/// A Hacker News item (story, comment, job, poll, or poll option).
public struct HNItem: Identifiable, Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, Hashable {
        case story
        case comment
        case job
        case poll
        case pollopt
        case unknown
    }

    public let id: Int
    public let kind: Kind
    public let author: String?
    public let time: Date
    public let title: String?
    public let text: String?
    public let url: URL?
    public var score: Int
    public var descendants: Int
    public let parentID: Int?
    public let storyID: Int?
    public let kids: [Int]
    public let isDeleted: Bool
    public let isDead: Bool

    /// Optional embedded child comments (populated when fetched via Algolia single-shot thread API).
    public var children: [HNItem]

    public init(
        id: Int,
        kind: Kind = .story,
        author: String? = nil,
        time: Date = Date(),
        title: String? = nil,
        text: String? = nil,
        url: URL? = nil,
        score: Int = 0,
        descendants: Int = 0,
        parentID: Int? = nil,
        storyID: Int? = nil,
        kids: [Int] = [],
        isDeleted: Bool = false,
        isDead: Bool = false,
        children: [HNItem] = []
    ) {
        self.id = id
        self.kind = kind
        self.author = author
        self.time = time
        self.title = title
        self.text = text
        self.url = url
        self.score = score
        self.descendants = descendants
        self.parentID = parentID
        self.storyID = storyID
        self.kids = kids
        self.isDeleted = isDeleted
        self.isDead = isDead
        self.children = children
    }

    /// Canonical Hacker News discussion URL for this item.
    public var hnURL: URL {
        URL(string: "https://news.ycombinator.com/item?id=\(id)")!
    }

    /// Clean, human-readable domain label (e.g. `github.com/apple`, `arxiv.org`, `news.ycombinator.com`).
    public var displayDomain: String? {
        guard let url, let host = url.host(percentEncoded: false)?.lowercased() else {
            return nil
        }
        let cleanedHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host

        // For popular multi-author hosts, show the first path segment just like HN does.
        let pathHosts: Set = [
            "github.com", "gitlab.com", "twitter.com", "x.com",
            "medium.com", "substack.com", "youtube.com", "gist.github.com",
        ]
        if pathHosts.contains(cleanedHost) {
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            if let first = parts.first, !first.hasPrefix("watch") {
                return "\(cleanedHost)/\(first)"
            }
        }
        return cleanedHost
    }

    /// Base host without `www.` for filtering and favicon lookups.
    public var rootHost: String? {
        guard let host = url?.host(percentEncoded: false)?.lowercased() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Clean display title with HTML entities decoded.
    public var cleanTitle: String {
        guard let title else { return "" }
        return HNHTMLParser.decodeEntities(title)
    }

    /// Whether this item has an external article link (vs. text-only Ask HN / self post).
    public var hasExternalLink: Bool {
        url != nil
    }

    /// Compact relative age string (`5m`, `3h`, `2d`, `1y`).
    public func relativeAge(from now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(time)))
        if seconds < 60 { return "now" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        if days < 30 { return "\(days)d" }
        let months = days / 30
        if months < 12 { return "\(months)mo" }
        let years = days / 365
        return "\(years)y"
    }
}

/// Utilities for stripping tracking parameters and generating archive fallback URLs.
public enum HNURLUtilities {
    private static let trackingParamPrefixes: [String] = [
        "utm_", "mc_", "oly_", "vero_", "hs", "mkt_",
    ]

    private static let trackingParamExact: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "yclid", "twclid",
        "igshid", "ref", "ref_src", "ref_url", "si", "s", "feature",
        "spm", "wickedid", "_hsenc", "_hsmi",
    ]

    /// Removes known analytics/tracking query parameters while preserving meaningful ones.
    public static func sanitized(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems, !items.isEmpty
        else {
            return url
        }
        let filtered = items.filter { item in
            let key = item.name.lowercased()
            if trackingParamExact.contains(key) { return false }
            for prefix in trackingParamPrefixes where key.hasPrefix(prefix) {
                return false
            }
            return true
        }
        components.queryItems = filtered.isEmpty ? nil : filtered
        return components.url ?? url
    }

    public enum ArchiveService: String, CaseIterable, Sendable, Identifiable {
        case archiveToday = "archive.today"
        case waybackMachine = "Wayback Machine"

        public var id: String { rawValue }

        public func archiveURL(for original: URL) -> URL? {
            let encoded = original.absoluteString
                .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
                ?? original.absoluteString
            switch self {
            case .archiveToday:
                return URL(string: "https://archive.today/newest/\(original.absoluteString)")
            case .waybackMachine:
                return URL(string: "https://web.archive.org/web/\(encoded)")
            }
        }
    }

    /// Extracts an HN item ID from a `news.ycombinator.com/item?id=...` or `toilethacker://item/...` URL.
    public static func extractItemID(from url: URL) -> Int? {
        if url.scheme == "toilethacker", url.host == "item", let first = url.pathComponents.dropFirst().first,
           let id = Int(first)
        {
            return id
        }
        if let host = url.host?.lowercased(), host.contains("ycombinator.com") {
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            if let idString = components?.queryItems?.first(where: { $0.name == "id" })?.value,
               let id = Int(idString)
            {
                return id
            }
        }
        return nil
    }
}
