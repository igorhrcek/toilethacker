import Foundation

/// Structured block representation of Hacker News comment or post body HTML.
public enum RichTextBlock: Sendable, Equatable, Hashable, Codable {
    case paragraph([RichTextSpan])
    case quote([RichTextSpan])
    case codeBlock(String)
}

/// Inline styled span within a Hacker News paragraph or quote.
public enum RichTextSpan: Sendable, Equatable, Hashable, Codable {
    case text(String)
    case italic(String)
    case code(String)
    case link(label: String, url: URL)
}

/// High-performance, zero-WebView, linear-time parser for Hacker News's HTML subset.
/// Safe to execute off the main thread; avoids `NSAttributedString(.html)` main-thread stalls.
public enum HNHTMLParser {
    /// Parses Hacker News HTML into lightweight renderable blocks.
    public static func parse(_ html: String) -> [RichTextBlock] {
        guard !html.isEmpty else { return [] }

        var blocks: [RichTextBlock] = []
        var currentSpans: [RichTextSpan] = []

        func flushParagraph() {
            let trimmed = trimEdgeWhitespace(currentSpans)
            currentSpans.removeAll(keepingCapacity: true)
            guard !trimmed.isEmpty else { return }

            if let quoteSpans = extractQuotePrefix(from: trimmed) {
                blocks.append(.quote(quoteSpans))
            } else {
                blocks.append(.paragraph(trimmed))
            }
        }

        let chars = Array(html.unicodeScalars)
        let count = chars.count
        var i = 0
        var textBuffer = ""

        func flushTextBuffer() {
            guard !textBuffer.isEmpty else { return }
            let decoded = decodeEntities(textBuffer)
            if !decoded.isEmpty {
                currentSpans.append(.text(decoded))
            }
            textBuffer.removeAll(keepingCapacity: true)
        }

        while i < count {
            if chars[i] == "<", let tagEnd = findChar(">", in: chars, from: i + 1) {
                let rawTag = String(String.UnicodeScalarView(chars[(i + 1) ..< tagEnd]))
                let lowerTag = rawTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

                if lowerTag == "p" || lowerTag.hasPrefix("p ") || lowerTag == "/p" {
                    flushTextBuffer()
                    flushParagraph()
                    i = tagEnd + 1
                    continue
                }

                if lowerTag == "br" || lowerTag == "br/" || lowerTag == "br /" {
                    flushTextBuffer()
                    currentSpans.append(.text("\n"))
                    i = tagEnd + 1
                    continue
                }

                if lowerTag == "pre" || lowerTag.hasPrefix("pre ") {
                    flushTextBuffer()
                    flushParagraph()
                    let closeRange = findClosingTag("pre", in: chars, from: tagEnd + 1)
                    let innerStart = tagEnd + 1
                    let innerEnd = closeRange?.lowerBound ?? count
                    var rawCode = String(String.UnicodeScalarView(chars[innerStart ..< innerEnd]))
                    rawCode = stripSurroundingTag("code", from: rawCode)
                    let decodedCode = decodeEntities(rawCode)
                        .trimmingCharacters(in: .newlines)
                    if !decodedCode.isEmpty {
                        blocks.append(.codeBlock(dedentCodeBlock(decodedCode)))
                    }
                    i = closeRange?.upperBound ?? count
                    continue
                }

                if lowerTag == "code" || lowerTag.hasPrefix("code ") {
                    flushTextBuffer()
                    let closeRange = findClosingTag("code", in: chars, from: tagEnd + 1)
                    let innerStart = tagEnd + 1
                    let innerEnd = closeRange?.lowerBound ?? count
                    let rawCode = String(String.UnicodeScalarView(chars[innerStart ..< innerEnd]))
                    let decoded = decodeEntities(rawCode)
                    if !decoded.isEmpty {
                        currentSpans.append(.code(decoded))
                    }
                    i = closeRange?.upperBound ?? count
                    continue
                }

                if lowerTag == "i" || lowerTag == "em" {
                    flushTextBuffer()
                    let tagName = lowerTag
                    let closeRange = findClosingTag(tagName, in: chars, from: tagEnd + 1)
                    let innerStart = tagEnd + 1
                    let innerEnd = closeRange?.lowerBound ?? count
                    let rawInner = String(String.UnicodeScalarView(chars[innerStart ..< innerEnd]))
                    let decoded = decodeEntities(stripTags(rawInner))
                    if !decoded.isEmpty {
                        currentSpans.append(.italic(decoded))
                    }
                    i = closeRange?.upperBound ?? count
                    continue
                }

                if lowerTag.hasPrefix("a ") || lowerTag == "a" {
                    flushTextBuffer()
                    let href = extractAttribute("href", from: rawTag)
                    let closeRange = findClosingTag("a", in: chars, from: tagEnd + 1)
                    let innerStart = tagEnd + 1
                    let innerEnd = closeRange?.lowerBound ?? count
                    let rawLabel = String(String.UnicodeScalarView(chars[innerStart ..< innerEnd]))
                    let decodedLabel = decodeEntities(stripTags(rawLabel))
                    if let href {
                        let decodedHref = decodeEntities(href)
                        if let url = URL(string: decodedHref) {
                            let label = decodedLabel.isEmpty ? decodedHref : decodedLabel
                            currentSpans.append(.link(label: label, url: url))
                        } else if !decodedLabel.isEmpty {
                            currentSpans.append(.text(decodedLabel))
                        }
                    } else if !decodedLabel.isEmpty {
                        currentSpans.append(.text(decodedLabel))
                    }
                    i = closeRange?.upperBound ?? count
                    continue
                }

                // Unknown or closing tag: skip cleanly.
                i = tagEnd + 1
                continue
            }

            textBuffer.unicodeScalars.append(chars[i])
            i += 1
        }

        flushTextBuffer()
        flushParagraph()
        return blocks
    }

    /// Extracts plain searchable text from pre-parsed `RichTextBlock`s without re-parsing HTML.
    public static func plainText(from blocks: [RichTextBlock]) -> String {
        blocks.map { block in
            switch block {
            case let .paragraph(spans), let .quote(spans):
                spans.map { span in
                    switch span {
                    case let .text(s), let .italic(s), let .code(s): s
                    case let .link(label, _): label
                    }
                }.joined()
            case let .codeBlock(code):
                code
            }
        }.joined(separator: "\n\n")
    }

    /// Extracts plain searchable text from Hacker News HTML.
    public static func plainText(from html: String) -> String {
        plainText(from: parse(html))
    }

    /// Decodes standard and numeric HTML entities in linear time.
    public static func decodeEntities(_ input: String) -> String {
        guard input.contains("&") else { return input }

        var result = ""
        result.reserveCapacity(input.count)
        let scalars = Array(input.unicodeScalars)
        let count = scalars.count
        var i = 0

        while i < count {
            if scalars[i] == "&" {
                var j = i + 1
                let maxEnd = min(count, i + 12)
                var foundSemicolon = false
                while j < maxEnd {
                    if scalars[j] == ";" {
                        foundSemicolon = true
                        break
                    }
                    if scalars[j] == "&" || scalars[j] == " " {
                        break
                    }
                    j += 1
                }

                if foundSemicolon {
                    let entity = String(String.UnicodeScalarView(scalars[(i + 1) ..< j]))
                    if let decoded = decodeSingleEntity(entity) {
                        result.append(decoded)
                        i = j + 1
                        continue
                    }
                }
            }
            result.unicodeScalars.append(scalars[i])
            i += 1
        }
        return result
    }

    // MARK: - Private Helpers

    private static func decodeSingleEntity(_ entity: String) -> String? {
        switch entity {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return " "
        case "mdash": return "—"
        case "ndash": return "–"
        case "hellip": return "…"
        case "lsquo": return "‘"
        case "rsquo": return "’"
        case "ldquo": return "“"
        case "rdquo": return "”"
        default:
            if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
                let hex = entity.dropFirst(2)
                if let codePoint = UInt32(hex, radix: 16), let scalar = UnicodeScalar(codePoint) {
                    return String(scalar)
                }
            } else if entity.hasPrefix("#") {
                let dec = entity.dropFirst(1)
                if let codePoint = UInt32(dec, radix: 10), let scalar = UnicodeScalar(codePoint) {
                    return String(scalar)
                }
            }
            return nil
        }
    }

    private static func findChar(
        _ target: UnicodeScalar,
        in chars: [UnicodeScalar],
        from start: Int
    ) -> Int? {
        var idx = start
        while idx < chars.count {
            if chars[idx] == target { return idx }
            idx += 1
        }
        return nil
    }

    private static func findClosingTag(
        _ name: String,
        in chars: [UnicodeScalar],
        from start: Int
    ) -> Range<Int>? {
        let needle = Array("</\(name)>".unicodeScalars)
        let needleCount = needle.count
        guard chars.count >= needleCount else { return nil }

        var i = start
        let limit = chars.count - needleCount
        while i <= limit {
            var matched = true
            for k in 0 ..< needleCount {
                let c = chars[i + k]
                let lower = (c.value >= 65 && c.value <= 90)
                    ? UnicodeScalar(c.value + 32)!
                    : c
                if lower != needle[k] {
                    matched = false
                    break
                }
            }
            if matched {
                return i ..< (i + needleCount)
            }
            i += 1
        }
        return nil
    }

    private static func stripSurroundingTag(_ tag: String, from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let openPrefix = "<\(tag)>"
        let closeSuffix = "</\(tag)>"
        if trimmed.lowercased().hasPrefix(openPrefix), trimmed.lowercased().hasSuffix(closeSuffix) {
            return String(trimmed.dropFirst(openPrefix.count).dropLast(closeSuffix.count))
        }
        return raw
    }

    private static func stripTags(_ raw: String) -> String {
        guard raw.contains("<") else { return raw }
        var output = ""
        var inTag = false
        for char in raw {
            if char == "<" {
                inTag = true
            } else if char == ">" {
                inTag = false
            } else if !inTag {
                output.append(char)
            }
        }
        return output
    }

    private static func isIdentifierByte(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) // A-Z
            || (byte >= 0x61 && byte <= 0x7A) // a-z
            || (byte >= 0x30 && byte <= 0x39) // 0-9
            || byte == 0x5F // _
            || byte == 0x2D // -
    }

    private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C
    }

    private static func lowerASCIIByte(_ byte: UInt8) -> UInt8 {
        (byte >= 0x41 && byte <= 0x5A) ? (byte + 32) : byte
    }

    private static func extractAttribute(_ name: String, from tagBody: String) -> String? {
        let nameBytes = name.utf8.map(lowerASCIIByte)
        guard !nameBytes.isEmpty else { return nil }
        let utf8 = tagBody.utf8
        let start = utf8.startIndex
        let end = utf8.endIndex
        var cursor = start

        while cursor < end {
            let atBoundary: Bool
            if cursor == start {
                atBoundary = true
            } else {
                let prev = utf8[utf8.index(before: cursor)]
                atBoundary = !isIdentifierByte(prev)
            }

            if atBoundary, lowerASCIIByte(utf8[cursor]) == nameBytes[0] {
                var idx = cursor
                var matched = true
                for target in nameBytes {
                    guard idx < end, lowerASCIIByte(utf8[idx]) == target else {
                        matched = false
                        break
                    }
                    idx = utf8.index(after: idx)
                }

                if matched {
                    while idx < end, isASCIIWhitespace(utf8[idx]) {
                        idx = utf8.index(after: idx)
                    }
                    if idx < end, utf8[idx] == 0x3D { // '='
                        idx = utf8.index(after: idx)
                        while idx < end, isASCIIWhitespace(utf8[idx]) {
                            idx = utf8.index(after: idx)
                        }
                        guard idx < end else { return nil }
                        let first = utf8[idx]
                        if first == 0x22 || first == 0x27 { // '"' or '\''
                            let valueStart = utf8.index(after: idx)
                            var valueEnd = valueStart
                            while valueEnd < end, utf8[valueEnd] != first {
                                valueEnd = utf8.index(after: valueEnd)
                            }
                            return valueEnd < end ? String(tagBody[valueStart ..< valueEnd]) : nil
                        }
                        let valueStart = idx
                        var valueEnd = valueStart
                        while valueEnd < end, !isASCIIWhitespace(utf8[valueEnd]), utf8[valueEnd] != 0x3E {
                            valueEnd = utf8.index(after: valueEnd)
                        }
                        return valueStart < valueEnd ? String(tagBody[valueStart ..< valueEnd]) : nil
                    }
                }
            }
            cursor = utf8.index(after: cursor)
        }
        return nil
    }

    private static func trimEdgeWhitespace(_ spans: [RichTextSpan]) -> [RichTextSpan] {
        var result = spans
        while let first = result.first {
            if case let .text(s) = first {
                if let start = s.firstIndex(where: { !$0.isWhitespace }) {
                    if start != s.startIndex {
                        result[0] = .text(String(s[start...]))
                    }
                    break
                } else {
                    result.removeFirst()
                }
            } else {
                break
            }
        }
        while let last = result.last {
            if case let .text(s) = last {
                var end = s.endIndex
                while end > s.startIndex {
                    let prev = s.index(before: end)
                    if s[prev].isWhitespace {
                        end = prev
                    } else {
                        break
                    }
                }
                if end == s.startIndex {
                    result.removeLast()
                } else {
                    if end != s.endIndex {
                        result[result.count - 1] = .text(String(s[..<end]))
                    }
                    break
                }
            } else {
                break
            }
        }
        return result
    }

    /// Detects HN-style quoted paragraphs (`> quoted text`) and returns the unprefixed spans.
    private static func extractQuotePrefix(from spans: [RichTextSpan]) -> [RichTextSpan]? {
        guard let first = spans.first else { return nil }
        switch first {
        case let .text(str):
            guard str.hasPrefix(">") else { return nil }
            var stripped = String(str.dropFirst())
            if stripped.hasPrefix(" ") { stripped.removeFirst() }
            var copy = spans
            if stripped.isEmpty {
                copy.removeFirst()
            } else {
                copy[0] = .text(stripped)
            }
            return copy.isEmpty ? nil : copy
        case let .italic(str):
            guard str.hasPrefix(">") else { return nil }
            var stripped = String(str.dropFirst())
            if stripped.hasPrefix(" ") { stripped.removeFirst() }
            var copy = spans
            if stripped.isEmpty {
                copy.removeFirst()
            } else {
                copy[0] = .italic(stripped)
            }
            return copy.isEmpty ? nil : copy
        default:
            return nil
        }
    }

    private static func dedentCodeBlock(_ code: String) -> String {
        let lines = code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !nonEmpty.isEmpty else { return code }
        let minIndent = nonEmpty.map { line in
            line.prefix(while: { $0 == " " }).count
        }.min() ?? 0
        guard minIndent > 0 else { return code }
        return lines.map { line in
            if line.count >= minIndent, line.prefix(minIndent).allSatisfy({ $0 == " " }) {
                return String(line.dropFirst(minIndent))
            }
            return line
        }.joined(separator: "\n")
    }
}
