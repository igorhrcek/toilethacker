import Foundation

/// High-speed, memory-cached OpenGraph / Twitter Card featured image fetcher.
/// Streams only up to 48 KB (stopping early at `</head>`) when using `URLSession`,
/// caches resolved image URLs & image bytes in memory, and coalesces duplicate requests.
public actor ArticlePreviewFetcher {
    public static let shared = ArticlePreviewFetcher()

    private struct URLCacheEntry: Sendable {
        let imageURL: URL?
    }

    private let http: HTTPClientProtocol?
    private let session: URLSession
    private var urlCache: [URL: URLCacheEntry] = [:]
    private var imageDataCache: [URL: Data] = [:]
    private var inFlightURL: [URL: Task<URL?, Never>] = [:]
    private var inFlightData: [URL: Task<Data?, Never>] = [:]

    private static let userAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    public init(http: HTTPClientProtocol? = nil) {
        self.http = http
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 8
        config.urlCache = URLCache.shared
        session = URLSession(configuration: config)
    }

    /// Synchronous cache lookup so views already backed by cached bytes paint on frame 0.
    public func cachedImageData(for articleURL: URL) -> Data? {
        imageDataCache[articleURL]
    }

    /// Resolves the article's featured image URL and downloads its image bytes (both cached in memory).
    public func featuredImageData(for articleURL: URL) async -> Data? {
        if let cached = imageDataCache[articleURL] {
            return cached
        }
        if let existing = inFlightData[articleURL] {
            return await existing.value
        }

        let task = Task<Data?, Never> {
            guard let imgURL = await self.featuredImageURL(for: articleURL) else {
                return nil
            }
            return await self.downloadImageBytes(from: imgURL)
        }

        inFlightData[articleURL] = task
        let data = await task.value
        inFlightData[articleURL] = nil

        if let data, !data.isEmpty {
            if imageDataCache.count > 120 {
                imageDataCache.removeAll(keepingCapacity: true)
            }
            imageDataCache[articleURL] = data
        }
        return data
    }

    /// Extracts and caches the OpenGraph / Twitter Card image URL for an article.
    public func featuredImageURL(for articleURL: URL) async -> URL? {
        if let cached = urlCache[articleURL] {
            return cached.imageURL
        }
        if let existing = inFlightURL[articleURL] {
            return await existing.value
        }

        let task = Task<URL?, Never> {
            await self.fetchAndParseImageURL(for: articleURL)
        }

        inFlightURL[articleURL] = task
        let resolved = await task.value
        inFlightURL[articleURL] = nil

        if urlCache.count > 400 {
            urlCache.removeAll(keepingCapacity: true)
        }
        urlCache[articleURL] = URLCacheEntry(imageURL: resolved)
        return resolved
    }

    private func fetchAndParseImageURL(for articleURL: URL) async -> URL? {
        if let http {
            let request = HTTPRequest(
                url: articleURL,
                headers: [
                    "Accept": "text/html,application/xhtml+xml;q=0.9,*/*;q=0.1",
                    "User-Agent": Self.userAgent,
                ]
            )
            guard let response = try? await http.send(request),
                  (200 ... 299).contains(response.statusCode),
                  !response.data.isEmpty
            else {
                return nil
            }
            let html = String(decoding: response.data.prefix(65536), as: UTF8.self)
            return Self.extractFeaturedImageURL(from: html, baseURL: response.url ?? articleURL)
        }

        // Fast streaming read: stop after 48 KB or as soon as `</head>` is encountered
        var urlRequest = URLRequest(url: articleURL)
        urlRequest.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.1", forHTTPHeaderField: "Accept")
        urlRequest.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        urlRequest.timeoutInterval = 5

        do {
            let (bytes, response) = try await session.bytes(for: urlRequest)
            guard let httpResp = response as? HTTPURLResponse,
                  (200 ... 299).contains(httpResp.statusCode)
            else {
                return nil
            }
            if let mime = httpResp.mimeType?.lowercased(), !mime.contains("html"), !mime.contains("xml") {
                return nil
            }

            var buffer = Data()
            buffer.reserveCapacity(16384)
            let maxBytes = 98304
            let headClose = Data("</head>".utf8)

            for try await byte in bytes {
                buffer.append(byte)
                if buffer.count >= maxBytes {
                    break
                }
                if buffer.count >= 7, byte == 0x3E /* '>' */ {
                    let tail = buffer.suffix(7)
                    if String(decoding: tail, as: UTF8.self).lowercased() == "</head>" || tail == headClose {
                        break
                    }
                }
            }

            let html = String(decoding: buffer, as: UTF8.self)
            return Self.extractFeaturedImageURL(from: html, baseURL: httpResp.url ?? articleURL)
        } catch {
            return nil
        }
    }

    private func downloadImageBytes(from imageURL: URL) async -> Data? {
        if let http {
            let request = HTTPRequest(url: imageURL, headers: ["User-Agent": Self.userAgent])
            guard let response = try? await http.send(request),
                  (200 ... 299).contains(response.statusCode),
                  !response.data.isEmpty,
                  response.data.count <= 6_000_000
            else {
                return nil
            }
            return response.data
        }

        var req = URLRequest(url: imageURL)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 6
        guard let (data, response) = try? await session.data(for: req),
              let httpResp = response as? HTTPURLResponse,
              (200 ... 299).contains(httpResp.statusCode),
              !data.isEmpty,
              data.count <= 6_000_000
        else {
            return nil
        }
        return data
    }

    /// Pure, deterministic HTML `<meta>` parser supporting `og:image`, `og:image:secure_url`,
    /// `twitter:image`, and `twitter:image:src` in any attribute order (safe with Unicode).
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

    /// Unicode-safe case-insensitive HTML attribute extractor operating directly on `tag`.
    private static func attributeValue(_ name: String, in tag: String) -> String? {
        var cursor = tag.startIndex

        while let range = tag.range(
            of: name,
            options: .caseInsensitive,
            range: cursor ..< tag.endIndex
        ) {
            if range.lowerBound > tag.startIndex {
                let prev = tag[tag.index(before: range.lowerBound)]
                if !prev.isWhitespace, prev != "/" {
                    cursor = range.upperBound
                    continue
                }
            }
            var idx = range.upperBound
            while idx < tag.endIndex, tag[idx].isWhitespace {
                idx = tag.index(after: idx)
            }
            guard idx < tag.endIndex, tag[idx] == "=" else {
                cursor = range.upperBound
                continue
            }
            idx = tag.index(after: idx)
            while idx < tag.endIndex, tag[idx].isWhitespace {
                idx = tag.index(after: idx)
            }
            guard idx < tag.endIndex else { return nil }

            let quote = tag[idx]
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
