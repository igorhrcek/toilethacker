import Foundation

/// Explains why a story was filtered out of the feed so the user can inspect "Blocked Posts".
public struct BlockedItem: Identifiable, Sendable, Equatable {
    public let item: HNItem
    public let reason: String

    public var id: Int { item.id }

    public init(item: HNItem, reason: String) {
        self.item = item
        self.reason = reason
    }
}

public struct FilterResult: Sendable, Equatable {
    public let visible: [HNItem]
    public let blocked: [BlockedItem]

    public init(visible: [HNItem], blocked: [BlockedItem]) {
        self.visible = visible
        self.blocked = blocked
    }
}

/// Fast, word-boundary-safe feed filter engine supporting:
/// - 1-tap "Block AI Posts" (without false positives on words like "air", "mail", "daily")
/// - Muted keywords, domains (including subdomains), and authors
/// - Hide read posts & hidden items
public enum ContentFilterEngine {
    /// Curated whole-word / phrase patterns for the "Block AI Posts" focus toggle.
    private static let aiTerms: [String] = [
        "ai", "agi", "llm", "llms", "gpt", #"gpt-\d[\w.-]*"#,
        "chatgpt", "openai", "anthropic", "claude", "gemini",
        "deepseek", "mistral", #"llama\s*\d*"#, "copilot",
        "midjourney", #"stable\s+diffusion"#, #"generative\s+ai"#,
        "agentic", #"vibe\s+cod(?:ing|er)"#, "ai-powered", "ai-generated",
    ]

    private static let aiPattern = #"(?i)(?:^|[^a-z0-9])("# + aiTerms.joined(separator: "|") + #")(?:$|[^a-z0-9])"#

    private static let aiRegex: NSRegularExpression? = try? NSRegularExpression(pattern: aiPattern)

    public static func matchesAI(_ text: String) -> Bool {
        guard let regex = aiRegex, !text.isEmpty else { return false }
        let range = NSRange(text.startIndex ..< text.endIndex, in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }

    public static func filter(
        items: [HNItem],
        settings: AppSettings,
        readIDs: Set<Int>,
        hiddenIDs: Set<Int>
    ) -> FilterResult {
        let keywords = settings.mutedKeywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        let domains = settings.mutedDomains
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        let users = Set(
            settings.mutedUsers
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )

        var visible: [HNItem] = []
        var blocked: [BlockedItem] = []
        visible.reserveCapacity(items.count)

        for item in items {
            if hiddenIDs.contains(item.id) {
                blocked.append(BlockedItem(item: item, reason: "Hidden"))
                continue
            }

            if settings.hideReadPosts && readIDs.contains(item.id) {
                blocked.append(BlockedItem(item: item, reason: "Already read"))
                continue
            }

            if let author = item.author?.lowercased(), users.contains(author) {
                blocked.append(BlockedItem(item: item, reason: "Muted user: \(author)"))
                continue
            }

            if let host = item.rootHost {
                if let matchedDomain = domains.first(where: { host == $0 || host.hasSuffix(".\($0)") }) {
                    blocked.append(BlockedItem(item: item, reason: "Muted domain: \(matchedDomain)"))
                    continue
                }
            }

            let title = item.cleanTitle
            if settings.blockAIPosts, matchesAI(title) {
                blocked.append(BlockedItem(item: item, reason: "AI filter"))
                continue
            }

            let lowerTitle = title.lowercased()
            if let matchedKeyword = keywords.first(where: { lowerTitle.contains($0) }) {
                blocked.append(BlockedItem(item: item, reason: "Muted keyword: \(matchedKeyword)"))
                continue
            }

            visible.append(item)
        }

        return FilterResult(visible: visible, blocked: blocked)
    }
}
