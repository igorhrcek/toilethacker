import Foundation

/// A Hacker News user profile.
public struct HNUser: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let created: Date
    public let karma: Int
    public let about: String?
    public let submitted: [Int]

    public var username: String { id }

    public init(
        id: String,
        created: Date = Date(),
        karma: Int = 0,
        about: String? = nil,
        submitted: [Int] = []
    ) {
        self.id = id
        self.created = created
        self.karma = karma
        self.about = about
        self.submitted = submitted
    }

    public var joinedFormatted: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: created)
    }

    public var profileURL: URL {
        URL(string: "https://news.ycombinator.com/user?id=\(id)")!
    }
}
