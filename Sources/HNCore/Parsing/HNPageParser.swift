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

    /// Parses the full live Hacker News comment tree directly from `news.ycombinator.com/item?id=...` HTML.
    /// Preserves exact HN ranking at every depth AND keeps `[flagged]` / `[deleted]` comments along with
    /// all live nested replies beneath them (which Algolia omits when indexing `dead` items).
    public static func parseWebThreadComments(
        fromHTML html: String,
        storyID: Int
    ) -> (comments: [HNItem], hasMorePages: Bool) {
        struct ParsedNode {
            let depth: Int
            var item: HNItem
        }

        let sliceStarts = findCommentRowStarts(in: html)

        guard !sliceStarts.isEmpty else {
            return ([], false)
        }

        var parsed: [ParsedNode] = []
        parsed.reserveCapacity(sliceStarts.count)

        for idx in sliceStarts.indices {
            let start = sliceStarts[idx]
            let end = (idx + 1 < sliceStarts.count) ? sliceStarts[idx + 1] : html.endIndex
            let slice = html[start ..< end]

            guard let id = extractFirstInt(after: "id=", in: slice) else { continue }
            let depth = extractFirstInt(after: "indent=", in: slice) ?? 0
            let author = extractUserID(in: slice)
            let time = extractCommentTimestamp(in: slice) ?? Date()
            let body = extractCommentBody(in: slice)

            let item = HNItem(
                id: id,
                kind: .comment,
                author: author,
                time: time,
                text: body.text,
                storyID: storyID,
                isDeleted: body.isDeleted,
                isDead: body.isDead
            )
            parsed.append(ParsedNode(depth: depth, item: item))
        }

        // Reconstruct nested children tree in O(N) using a parent stack.
        var roots: [HNItem] = []
        var stack: [ParsedNode] = []

        func flushStack(downTo targetDepth: Int) {
            while let last = stack.last, last.depth >= targetDepth {
                let finished = stack.removeLast()
                if !stack.isEmpty {
                    let parentID = stack[stack.count - 1].item.id
                    let attached = withParentID(finished.item, parentID: parentID)
                    stack[stack.count - 1].item.children.append(attached)
                } else {
                    roots.append(withParentID(finished.item, parentID: storyID))
                }
            }
        }

        for node in parsed {
            flushStack(downTo: node.depth)
            stack.append(node)
        }
        flushStack(downTo: 0)

        let tailStart = html.utf8.index(
            html.utf8.endIndex,
            offsetBy: -16384,
            limitedBy: html.utf8.startIndex
        ) ?? html.utf8.startIndex
        let tail = html[tailStart...]
        let hasMorePages = tail.contains("class=\"morelink\"") || tail.contains("class='morelink'")
        return (roots, hasMorePages)
    }

    /// Single-pass O(N) UTF-8 byte scan matching `class="athing comtr` or `class='athing comtr`.
    private static func findCommentRowStarts(in html: String) -> [String.Index] {
        let utf8 = html.utf8
        let prefix: [UInt8] = [0x63, 0x6C, 0x61, 0x73, 0x73, 0x3D] // "class="
        let suffix: [UInt8] = [
            0x61, 0x74, 0x68, 0x69, 0x6E, 0x67, 0x20, 0x63, 0x6F, 0x6D, 0x74, 0x72,
        ] // "athing comtr"
        let minPatternLength = prefix.count + 1 + suffix.count
        guard utf8.count >= minPatternLength else { return [] }

        var starts: [String.Index] = []
        starts.reserveCapacity(128)
        let end = utf8.endIndex
        var cursor = utf8.startIndex

        while cursor < end {
            guard utf8[cursor] == 0x63 else { // 'c'
                cursor = utf8.index(after: cursor)
                continue
            }

            var idx = cursor
            var matchedPrefix = true
            for byte in prefix {
                guard idx < end, utf8[idx] == byte else {
                    matchedPrefix = false
                    break
                }
                idx = utf8.index(after: idx)
            }
            guard matchedPrefix, idx < end else {
                cursor = utf8.index(after: cursor)
                continue
            }

            let quote = utf8[idx]
            guard quote == 0x22 || quote == 0x27 else { // '"' or '\''
                cursor = utf8.index(after: cursor)
                continue
            }
            idx = utf8.index(after: idx)

            var matchedSuffix = true
            for byte in suffix {
                guard idx < end, utf8[idx] == byte else {
                    matchedSuffix = false
                    break
                }
                idx = utf8.index(after: idx)
            }
            if matchedSuffix {
                starts.append(cursor)
                cursor = idx
            } else {
                cursor = utf8.index(after: cursor)
            }
        }
        return starts
    }

    private static func withParentID(_ item: HNItem, parentID: Int) -> HNItem {
        HNItem(
            id: item.id,
            kind: item.kind,
            author: item.author,
            time: item.time,
            title: item.title,
            text: item.text,
            url: item.url,
            score: item.score,
            descendants: item.descendants,
            parentID: parentID,
            storyID: item.storyID,
            kids: item.children.map(\.id),
            isDeleted: item.isDeleted,
            isDead: item.isDead,
            children: item.children
        )
    }

    private static func extractFirstInt(after token: String, in slice: Substring) -> Int? {
        guard let range = slice.range(of: token) else { return nil }
        var idx = range.upperBound
        while idx < slice.endIndex, slice[idx] == "\"" || slice[idx] == "'" || slice[idx] == " " {
            idx = slice.index(after: idx)
        }
        let start = idx
        while idx < slice.endIndex, slice[idx].isASCII, slice[idx].isNumber {
            idx = slice.index(after: idx)
        }
        guard start < idx else { return nil }
        return Int(slice[start ..< idx])
    }

    private static func extractUserID(in slice: Substring) -> String? {
        guard let range = slice.range(of: "href=\"user?id=") ?? slice.range(of: "href='user?id=") else {
            return nil
        }
        let start = range.upperBound
        guard let end = slice[start...].firstIndex(where: { $0 == "\"" || $0 == "'" || $0 == "&" }) else {
            return nil
        }
        let raw = String(slice[start ..< end])
        return raw.isEmpty ? nil : HNHTMLParser.decodeEntities(raw)
    }

    private static func extractCommentTimestamp(in slice: Substring) -> Date? {
        guard let ageRange = slice.range(of: "class=\"age\"") ?? slice.range(of: "class='age'"),
              let titleRange = slice.range(of: "title=", range: ageRange.upperBound ..< slice.endIndex)
        else {
            return nil
        }
        let idx = titleRange.upperBound
        guard idx < slice.endIndex else { return nil }
        let quote = slice[idx]
        guard quote == "\"" || quote == "'" else { return nil }
        let valStart = slice.index(after: idx)
        guard let valEnd = slice[valStart...].firstIndex(of: quote) else { return nil }
        let raw = slice[valStart ..< valEnd].trimmingCharacters(in: .whitespacesAndNewlines)

        // HN emits either "2026-12-31T21:21:08" or "2026-12-31T21:21:08 1798752068".
        if let spaceIdx = raw.firstIndex(of: " ") {
            let tail = raw[raw.index(after: spaceIdx)...]
            if let epoch = TimeInterval(tail.split(separator: " ").first ?? tail[...]) {
                return Date(timeIntervalSince1970: epoch)
            }
        }
        let firstPart = raw.split(separator: " ").first.map(String.init) ?? raw
        if let fastDate = parseISO8601UTCDateFast(firstPart) {
            return fastDate
        }
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [
            .withFullDate,
            .withTime,
            .withDashSeparatorInDate,
            .withColonSeparatorInTime,
        ]
        return isoFormatter.date(from: firstPart.hasSuffix("Z") ? firstPart : "\(firstPart)Z")
    }

    /// Zero-allocation ASCII parser for HN timestamps shaped `YYYY-MM-DDTHH:MM:SS[Z]`.
    private static func parseISO8601UTCDateFast(_ value: String) -> Date? {
        let bytes = Array(value.utf8)
        guard bytes.count == 19 || (bytes.count == 20 && bytes[19] == 0x5A),
              bytes[4] == 0x2D, bytes[7] == 0x2D,
              bytes[10] == 0x54, bytes[13] == 0x3A, bytes[16] == 0x3A
        else {
            return nil
        }

        func digit(_ b: UInt8) -> Int? {
            guard b >= 0x30, b <= 0x39 else { return nil }
            return Int(b - 0x30)
        }
        func num2(_ i: Int) -> Int? {
            guard let a = digit(bytes[i]), let b = digit(bytes[i + 1]) else { return nil }
            return a * 10 + b
        }
        func num4(_ i: Int) -> Int? {
            guard let a = digit(bytes[i]), let b = digit(bytes[i + 1]),
                  let c = digit(bytes[i + 2]), let d = digit(bytes[i + 3])
            else {
                return nil
            }
            return a * 1000 + b * 100 + c * 10 + d
        }

        guard let year = num4(0), let month = num2(5), let day = num2(8),
              let hour = num2(11), let minute = num2(14), let second = num2(17),
              (1 ... 12).contains(month), (1 ... 31).contains(day),
              (0 ... 23).contains(hour), (0 ... 59).contains(minute), (0 ... 60).contains(second)
        else {
            return nil
        }

        // Howard Hinnant's civil-from-days inverse for UTC epoch seconds.
        let y = Int64(year) - (month <= 2 ? 1 : 0)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let m = Int64(month)
        let d = Int64(day)
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146_097 + doe - 719_468
        let seconds = days * 86400 + Int64(hour) * 3600 + Int64(minute) * 60 + Int64(second)
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    private struct ParsedCommentBody {
        let text: String?
        let isDead: Bool
        let isDeleted: Bool
    }

    private static func extractCommentBody(in slice: Substring) -> ParsedCommentBody {
        if let commStart = slice.range(of: "class=\"commtext") ?? slice.range(of: "class='commtext"),
           let openClose = slice[commStart.upperBound...].firstIndex(of: ">")
        {
            let bodyStart = slice.index(after: openClose)
            let bodyEnd = slice.range(of: "</div><div class=\"reply\"", range: bodyStart ..< slice.endIndex)?
                .lowerBound
                ?? slice.range(of: "</div><div class='reply'", range: bodyStart ..< slice.endIndex)?
                .lowerBound
                ?? slice.range(of: "<div class=\"reply\"", range: bodyStart ..< slice.endIndex)?.lowerBound
                ?? slice.range(of: "</div>", range: bodyStart ..< slice.endIndex)?.lowerBound
                ?? slice.endIndex
            let body = String(slice[bodyStart ..< bodyEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
            return ParsedCommentBody(text: body.isEmpty ? nil : body, isDead: false, isDeleted: false)
        }

        if let commentDiv = slice.range(of: "class=\"comment") ?? slice.range(of: "class='comment") {
            let tail = slice[commentDiv.upperBound...]
            let endIdx = tail.range(of: "<div class=\"reply\"")?.lowerBound
                ?? tail.range(of: "<div class='reply'")?.lowerBound
                ?? tail.endIndex
            let raw = String(tail[..<endIdx]).lowercased()
            if raw.contains("[deleted]") {
                return ParsedCommentBody(text: "[deleted]", isDead: false, isDeleted: true)
            }
            if raw.contains("[flagged]") || raw.contains("[dead]") {
                return ParsedCommentBody(text: "[flagged]", isDead: true, isDeleted: false)
            }
        }

        return ParsedCommentBody(text: nil, isDead: true, isDeleted: false)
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
