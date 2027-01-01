import Foundation

/// Fast regex/scanner utilities for extracting Hacker News form tokens, action URLs,
/// authentication cookies, errors, and special feed item IDs from `news.ycombinator.com` HTML.
public enum HNPageParser {
    /// Extracts a hidden or regular `<input name="..." value="...">` value from HN HTML.
    public static func extractInputValue(named name: String, in html: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let patterns = [
            #"<input[^>]*\bname\s*=\s*["']\#(escaped)["'][^>]*\bvalue\s*=\s*["']([^"']*)["']"#,
            #"<input[^>]*\bvalue\s*=\s*["']([^"']*)["'][^>]*\bname\s*=\s*["']\#(escaped)["']"#,
        ]
        let nsRange = NSRange(html.startIndex ..< html.endIndex, in: html)
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: html, range: nsRange),
               let valueRange = Range(match.range(at: 1), in: html)
            {
                return HNHTMLParser.decodeEntities(String(html[valueRange]))
            }
        }
        return nil
    }

    /// Extracts the `auth` query token for an authenticated HN action (`vote`, `fave`, `hide`, `flag`).
    public static func extractActionAuthToken(
        action: String,
        itemID: Int,
        in html: String
    ) -> String? {
        let escapedAction = NSRegularExpression.escapedPattern(for: action)
        let pattern = #"href\s*=\s*["']\#(escapedAction)\?[^"']*\bid=\#(itemID)\b[^"']*["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsRange = NSRange(html.startIndex ..< html.endIndex, in: html)
        let matches = regex.matches(in: html, range: nsRange)
        for match in matches {
            guard let range = Range(match.range, in: html) else { continue }
            let snippet = HNHTMLParser.decodeEntities(String(html[range]))
            if let authRange = snippet.range(of: #"auth=([a-fA-F0-9]+)"#, options: .regularExpression) {
                let tokenPart = snippet[authRange]
                return String(tokenPart.dropFirst("auth=".count))
            }
        }
        return nil
    }

    /// Extracts the full relative href for an authenticated action (e.g. `vote?id=123&how=up&auth=abc`).
    public static func extractActionHref(
        action: String,
        itemID: Int,
        extraFilter: String? = nil,
        in html: String
    ) -> String? {
        let escapedAction = NSRegularExpression.escapedPattern(for: action)
        let pattern = #"href\s*=\s*["'](\#(escapedAction)\?[^"']*\bid=\#(itemID)\b[^"']*)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsRange = NSRange(html.startIndex ..< html.endIndex, in: html)
        let matches = regex.matches(in: html, range: nsRange)
        for match in matches {
            guard let range = Range(match.range(at: 1), in: html) else { continue }
            let href = HNHTMLParser.decodeEntities(String(html[range]))
            if let extraFilter, !href.contains(extraFilter) {
                continue
            }
            return href
        }
        return nil
    }

    /// Extracts story IDs in rank order from HN HTML listing pages (`active`, `classic`, `pool`, `favorites`,
    /// etc.).
    public static func extractStoryIDs(fromFeedHTML html: String) -> [Int] {
        let pattern = #"class\s*=\s*["']athing[^"']*["'][^>]*\bid\s*=\s*["'](\d+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let nsRange = NSRange(html.startIndex ..< html.endIndex, in: html)
        var ids: [Int] = []
        var seen: Set<Int> = []
        for match in regex.matches(in: html, range: nsRange) {
            if let range = Range(match.range(at: 1), in: html),
               let id = Int(html[range]),
               seen.insert(id).inserted
            {
                ids.append(id)
            }
        }
        return ids
    }

    /// Extracts the `user=...` session cookie value from HTTP response headers.
    public static func extractUserCookie(fromHeaders headers: [String: String]) -> String? {
        for (key, value) in headers where key.lowercased() == "set-cookie" {
            // Multiple cookies may be comma-joined by URLSession.
            let segments = value.components(separatedBy: ";")
            for segment in segments {
                let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.hasPrefix("user=") {
                    let cookieVal = String(trimmed.dropFirst("user=".count))
                    if !cookieVal.isEmpty {
                        return cookieVal
                    }
                }
                // Handle comma-separated second Set-Cookie header merged into one string
                if let range = trimmed.range(of: #"(?:^|,\s*)user=([^;\s,]+)"#, options: .regularExpression) {
                    let matched = String(trimmed[range])
                    if let eq = matched.range(of: "user=") {
                        let cookieVal = String(matched[eq.upperBound...])
                        if !cookieVal.isEmpty {
                            return cookieVal
                        }
                    }
                }
            }
        }
        return nil
    }

    /// Detects and maps Hacker News login/signup/action HTML error messages to typed `HNError`s.
    public static func detectError(inHTML html: String) -> HNError? {
        let lower = html.lowercased()

        if lower.contains("bad login") {
            return .invalidCredentials
        }
        if lower.contains("that username is taken") {
            return .usernameTaken
        }
        if lower.contains("usernames can only contain") {
            return .invalidAccountInput(
                "Usernames can only contain letters, digits, dashes, and underscores (2–15 characters)."
            )
        }
        if lower.contains("passwords should be at least") {
            return .invalidAccountInput("Passwords must be at least 8 characters long.")
        }
        if lower.contains("please choose a different username") {
            return .usernameTaken
        }
        if lower.contains("you're posting too fast") || lower.contains("too fast") {
            return .rateLimited("You're posting too fast. Hacker News asks you to slow down for a moment.")
        }
        if lower.contains("sorry, we're not able to serve your requests this quickly") {
            return .rateLimited("Hacker News rate-limited this request. Try again in a few seconds.")
        }
        if lower.contains("unknown or expired link") {
            return .expiredToken
        }
        if lower.contains("you have to be logged in") {
            return .notAuthenticated
        }
        if lower.contains("can't make that vote") || lower.contains("can't do that") {
            return .actionRejected("Hacker News rejected this action for your account.")
        }
        if lower.contains("that url was recently submitted") {
            return .actionRejected("That URL was already submitted recently on Hacker News.")
        }
        return nil
    }
}
