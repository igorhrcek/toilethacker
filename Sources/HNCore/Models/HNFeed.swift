import Foundation

/// All Hacker News feed endpoints, cleanly divided into primary feeds and extended feeds.
public enum HNFeed: String, CaseIterable, Codable, Sendable, Identifiable, Hashable {
    case top
    case best
    case new
    case ask
    case show
    case jobs
    case active
    case classic
    case pool
    case frontYesterday
    case highScore100
    case highScore300

    public var id: String { rawValue }

    public static let primaryFeeds: [HNFeed] = [.top, .best, .new, .ask, .show, .jobs]
    public static let extendedFeeds: [HNFeed] = [
        .active,
        .classic,
        .pool,
        .frontYesterday,
        .highScore100,
        .highScore300,
    ]

    public var title: String {
        switch self {
        case .top: "Top"
        case .best: "Best"
        case .new: "New"
        case .ask: "Ask"
        case .show: "Show"
        case .jobs: "Jobs"
        case .active: "Active"
        case .classic: "Classic"
        case .pool: "Second Chance"
        case .frontYesterday: "Yesterday"
        case .highScore100: "100+ Points"
        case .highScore300: "300+ Points"
        }
    }

    public var subtitle: String {
        switch self {
        case .top: "Front page stories right now"
        case .best: "Highest-voted recent stories"
        case .new: "Latest submissions in real time"
        case .ask: "Questions & community discussions"
        case .show: "Projects built by the community"
        case .jobs: "YC startup roles"
        case .active: "Most active discussions"
        case .classic: "Classic ranking algorithm"
        case .pool: "Overlooked stories given a second look"
        case .frontYesterday: "Yesterday's front page highlights"
        case .highScore100: "Recent stories above 100 points"
        case .highScore300: "Standout stories above 300 points"
        }
    }

    public var systemImage: String {
        switch self {
        case .top: "flame"
        case .best: "star"
        case .new: "clock"
        case .ask: "bubble.left.and.bubble.right"
        case .show: "sparkles"
        case .jobs: "briefcase"
        case .active: "waveform.path.ecg"
        case .classic: "newspaper"
        case .pool: "arrow.triangle.2.circlepath"
        case .frontYesterday: "calendar"
        case .highScore100: "arrow.up.circle"
        case .highScore300: "crown"
        }
    }

    /// Firebase endpoint path when backed directly by the official HN Firebase API.
    public var firebasePath: String? {
        switch self {
        case .top: "topstories"
        case .best: "beststories"
        case .new: "newstories"
        case .ask: "askstories"
        case .show: "showstories"
        case .jobs: "jobstories"
        default: nil
        }
    }

    /// Web path on news.ycombinator.com when backed by HN's HTML endpoints.
    public var webPath: String? {
        switch self {
        case .active: "active"
        case .classic: "classic"
        case .pool: "pool"
        default: nil
        }
    }
}
