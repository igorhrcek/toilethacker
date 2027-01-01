import Foundation

/// Lightweight, memory-cached OpenGraph / Twitter Card featured image fetcher.
/// Reads only the first chunk of HTML, extracts `og:image` / `twitter:image`,
/// caches both hits and misses in memory, and coalesces duplicate in-flight requests.
public actor ArticlePreviewFetcher {
    public static let shared = ArticlePreviewFetcher()

    private struct CacheEntry: Sendable {
        let imageURL: URL?
    }

    private let http: HTTPClientProtocol
    private var cache: [URL: CacheEntry] = [:]
    private var inFlight: [URL: Task<URL?, Never>] = [:]

    public init(http: HTTPClientProtocol = URLSessionHTTPClient()) {
        self.http = http
    }

    public func featuredImageURL(for articleURL: URL) async -> URL? {
        if let cached = cache[articleURL] {
            return cached.imageURL
        }
        if let existing = inFlight[articleURL] {
            return await existing.value
        }

        let httpClient = http
        let userAgent =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) " +
            "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        let task = Task<URL?, Never> {
            let request = HTTPRequest(
                url: articleURL,
                headers: [
                    "Accept": "text/html,application/xhtml+xml;q=0.9,*/*;q=0.1",
                    "User-Agent": userAgent,
                ]
            )
            guard let response = try? await httpClient.send(request),
                  (200 ... 299).contains(response.statusCode),
                  !response.data.isEmpty
            else {
                return nil
            }
            // Only scan the first 64 KB where `<head>` metadata lives
            let slice = response.data.prefix(65536)
            let html = String(decoding: slice, as: UTF8.self)
            return Self.extractFeaturedImageURL(from: html, baseURL: response.url ?? articleURL)
        }

        inFlight[articleURL] = task
        let resolved = await task.value
        inFlight[articleURL] = nil

        if cache.count > 400 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[articleURL] = CacheEntry(imageURL: resolved)
        return resolved
    }

    /// Pure, deterministic HTML `<meta>` parser supporting `og:image`, `og:image:secure_url`,
    /// `twitter:image`, and `twitter:image:src` in any attribute order.
    public static func extractFeaturedImageURL(from html: String, baseURL: URL) -> URL? {
        let priorityKeys = [
            "og:image:secure_url",
            "og:image",
            "twitter:image",
            "twitter:image:src",
        ]

        var found: [String: String] = [:]
        var searchStart = html.startIndex

        while let tagRange = html.range(
            of: "<meta",
            options: .caseInsensitive,
            range: searchStart ..< html.endIndex
        ) {
            guard let closeIdx = html[tagRange.upperBound...].firstIndex(of: ">") else {
                break
            }
            let tagBody = String(html[tagRange.upperBound ..< closeIdx])
            searchStart = html.index(after: closeIdx)

            let key = (
                attributeValue("property", in: tagBody) ?? attributeValue("name", in: tagBody)
            )?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

            if let key, priorityKeys.contains(key), found[key] == nil,
               let content = attributeValue("content", in: tagBody), !content.isEmpty
            {
                found[key] = HNHTMLParser.decodeEntities(content)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }

            if found["og:image:secure_url"] != nil || found["og:image"] != nil {
                break
            }
        }

        for key in priorityKeys {
            guard let raw = found[key],
                  let resolved = resolveImageURL(raw, baseURL: baseURL)
            else { continue }
            return resolved
        }
        return nil
    }

    private static func resolveImageURL(_ raw: String, baseURL: URL) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.lowercased().hasPrefix("data:") else { return nil }
        let candidateString = trimmed.hasPrefix("//") ? "https:\(trimmed)" : trimmed
        guard let url = URL(string: candidateString, relativeTo: baseURL)?.absoluteURL,
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http"
        else {
            return nil
        }
        let ext = url.pathExtension.lowercased()
        if ext == "ico" || ext == "svg" {
            return nil
        }
        return url
    }

    private static func attributeValue(_ name: String, in tag: String) -> String? {
        let lower = tag.lowercased()
        var cursor = lower.startIndex

        while let range = lower.range(of: name, range: cursor ..< lower.endIndex) {
            // Ensure whole attribute name boundary before `name`
            if range.lowerBound > lower.startIndex {
                let prev = lower[lower.index(before: range.lowerBound)]
                if !prev.isWhitespace, prev != "/" {
                    cursor = range.upperBound
                    continue
                }
            }
            var idx = range.upperBound
            while idx < lower.endIndex, lower[idx].isWhitespace {
                idx = lower.index(after: idx)
            }
            guard idx < lower.endIndex, lower[idx] == "=" else {
                cursor = range.upperBound
                continue
            }
            idx = lower.index(after: idx)
            while idx < lower.endIndex, lower[idx].isWhitespace {
                idx = lower.index(after: idx)
            }
            guard idx < lower.endIndex else { return nil }

            let quote = lower[idx]
            if quote == "\"" || quote == "'" {
                let valStart = tag.index(after: idx)
                guard let valEnd = tag[valStart...].firstIndex(of: quote) else { return nil }
                return String(tag[valStart ..< valEnd])
            } else {
                let valStart = idx
                var valEnd = valStart
                while valEnd < tag.endIndex, !tag[valEnd].isWhitespace {
                    valEnd = tag.index(after: valEnd)
                }
                return String(tag[valStart ..< valEnd])
            }
        }
        return nil
    }
}
