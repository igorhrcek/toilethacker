import Foundation

/// Synchronous cache state for an article's featured preview image bytes.
public enum ArticlePreviewCacheState: Sendable, Equatable {
    /// Preview has not been checked yet (or is still loading).
    case pending
    /// Confirmed that this article has no usable featured preview image.
    case noImage
    /// Valid raw image bytes are already cached in memory.
    case imageData(Data)
}

/// Thread-safe, lock-protected LRU cache enabling synchronous Frame-0 lookups from UI code
/// without hopping to an actor.
private final class PreviewMemoryCache: @unchecked Sendable {
    private let lock = NSLock()
    private var imageDataByURL: [URL: Data] = [:]
    private var imageDataOrder: [URL] = []
    private var noImageURLs: Set<URL> = []
    private var noImageOrder: [URL] = []

    private let maxImageEntries = 160
    private let maxNoImageEntries = 600

    private static let unsupportedExtensions: Set<String> = [
        "pdf", "zip", "tar", "gz", "bz2", "xz", "7z", "rar",
        "mp4", "mov", "m4v", "webm", "avi", "mkv",
        "mp3", "wav", "m4a", "flac", "ogg",
        "dmg", "pkg", "exe", "msi", "apk", "iso", "bin",
        "csv", "json", "xml", "txt", "svg", "ico",
    ]

    static func isUnsupportedArticleURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            return true
        }
        let ext = url.pathExtension.lowercased()
        return !ext.isEmpty && unsupportedExtensions.contains(ext)
    }

    func state(for url: URL) -> ArticlePreviewCacheState {
        if Self.isUnsupportedArticleURL(url) {
            return .noImage
        }
        lock.lock()
        defer { lock.unlock() }
        if let data = imageDataByURL[url] {
            touchImageLocked(url)
            return .imageData(data)
        }
        if noImageURLs.contains(url) {
            return .noImage
        }
        return .pending
    }

    func setImageData(_ data: Data, for url: URL) {
        lock.lock()
        defer { lock.unlock() }
        noImageURLs.remove(url)
        imageDataByURL[url] = data
        touchImageLocked(url)
        while imageDataOrder.count > maxImageEntries {
            let evicted = imageDataOrder.removeFirst()
            imageDataByURL.removeValue(forKey: evicted)
        }
    }

    func setNoImage(for url: URL) {
        lock.lock()
        defer { lock.unlock() }
        if imageDataByURL.removeValue(forKey: url) != nil {
            imageDataOrder.removeAll { $0 == url }
        }
        if noImageURLs.insert(url).inserted {
            noImageOrder.append(url)
            while noImageOrder.count > maxNoImageEntries {
                let evicted = noImageOrder.removeFirst()
                noImageURLs.remove(evicted)
            }
        }
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        imageDataByURL.removeAll(keepingCapacity: false)
        imageDataOrder.removeAll(keepingCapacity: false)
        noImageURLs.removeAll(keepingCapacity: false)
        noImageOrder.removeAll(keepingCapacity: false)
    }

    private func touchImageLocked(_ url: URL) {
        if let idx = imageDataOrder.firstIndex(of: url) {
            imageDataOrder.remove(at: idx)
        }
        imageDataOrder.append(url)
    }
}

/// High-speed, memory-cached OpenGraph / Twitter Card featured image fetcher.
/// Streams only up to 96 KB (stopping early at `</head>`) when using `URLSession`,
/// exposes synchronous Frame-0 cache lookups (including negative results), coalesces
/// duplicate requests, and supports bounded-concurrency lookahead preloading.
public actor ArticlePreviewFetcher {
    public static let shared = ArticlePreviewFetcher()

    private struct URLCacheEntry: Sendable {
        let imageURL: URL?
    }

    private enum FetchOutcome<T: Sendable>: Sendable {
        case resolved(T)
        case cancelled
    }

    private let http: HTTPClientProtocol?
    private let session: URLSession
    private let memoryCache = PreviewMemoryCache()
    private var urlCache: [URL: URLCacheEntry] = [:]
    private var urlCacheOrder: [URL] = []
    private var inFlightURL: [URL: Task<FetchOutcome<URL?>, Never>] = [:]
    private var inFlightData: [URL: Task<FetchOutcome<Data?>, Never>] = [:]

    private let maxURLEntries = 500

    private static let userAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    public init(http: HTTPClientProtocol? = nil) {
        self.http = http
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 8
        config.httpMaximumConnectionsPerHost = 4
        config.urlCache = URLCache.shared
        session = URLSession(configuration: config)
    }

    /// Fast, synchronous in-memory cache lookup callable directly from SwiftUI `init` / `body`
    /// without actor hops. Returns `.imageData`, `.noImage`, or `.pending`.
    public nonisolated func cachedState(for articleURL: URL) -> ArticlePreviewCacheState {
        memoryCache.state(for: articleURL)
    }

    /// Fast synchronous lookup for cached raw image bytes.
    public nonisolated func cachedImageData(for articleURL: URL) -> Data? {
        if case let .imageData(data) = memoryCache.state(for: articleURL) {
            return data
        }
        return nil
    }

    /// Marks an article URL as having no decodable preview image (e.g. corrupt or non-image bytes)
    /// so views synchronously skip rendering a placeholder on future appearances.
    public nonisolated func markImageInvalid(for articleURL: URL) {
        memoryCache.setNoImage(for: articleURL)
    }

    /// Clears all in-memory preview caches (useful for testing or user cache reset).
    public func clearCache() {
        memoryCache.clear()
        urlCache.removeAll(keepingCapacity: false)
        urlCacheOrder.removeAll(keepingCapacity: false)
    }

    /// Proactively resolves OpenGraph preview URLs and downloads image bytes for `urls`
    /// with bounded concurrency. Skips URLs already cached (positive or negative).
    /// Calls `onImageData` on a background task as each image's bytes arrive so UI layers
    /// can decode images off the main thread before rows enter the viewport.
    public func preload(
        urls: [URL],
        maxConcurrent: Int = 5,
        onImageData: (@Sendable (URL, Data) async -> Void)? = nil
    ) async {
        guard !urls.isEmpty else { return }

        var seen = Set<URL>()
        var queue: [URL] = []
        queue.reserveCapacity(urls.count)

        for url in urls where seen.insert(url).inserted {
            switch memoryCache.state(for: url) {
            case .noImage:
                continue
            case let .imageData(data):
                if let onImageData {
                    await onImageData(url, data)
                }
            case .pending:
                queue.append(url)
            }
        }

        guard !queue.isEmpty else { return }
        let limit = max(1, min(maxConcurrent, 8))

        await withTaskGroup(of: Void.self) { group in
            var nextIndex = 0

            func launchNext() {
                guard !Task.isCancelled, nextIndex < queue.count else { return }
                let url = queue[nextIndex]
                nextIndex += 1
                group.addTask(priority: .utility) {
                    guard !Task.isCancelled else { return }
                    if let data = await self.featuredImageData(for: url) {
                        guard !Task.isCancelled else { return }
                        if let onImageData {
                            await onImageData(url, data)
                        }
                    }
                }
            }

            for _ in 0 ..< min(limit, queue.count) {
                launchNext()
            }

            while await group.next() != nil {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                launchNext()
            }
        }
    }

    /// Resolves the article's featured image URL and downloads its image bytes (both cached in memory).
    public func featuredImageData(for articleURL: URL) async -> Data? {
        switch memoryCache.state(for: articleURL) {
        case let .imageData(cached):
            return cached
        case .noImage:
            return nil
        case .pending:
            break
        }

        if let existing = inFlightData[articleURL] {
            switch await existing.value {
            case let .resolved(data):
                return data
            case .cancelled:
                return nil
            }
        }

        let task = Task<FetchOutcome<Data?>, Never> {
            let urlOutcome = await self.featuredImageURLOutcome(for: articleURL)
            switch urlOutcome {
            case .cancelled:
                return .cancelled
            case let .resolved(imgURL):
                guard let imgURL else {
                    return .resolved(nil)
                }
                return await self.downloadImageBytes(from: imgURL)
            }
        }

        inFlightData[articleURL] = task
        let outcome = await task.value
        inFlightData[articleURL] = nil

        switch outcome {
        case .cancelled:
            return nil
        case let .resolved(data):
            if let data, !data.isEmpty {
                memoryCache.setImageData(data, for: articleURL)
                return data
            } else {
                memoryCache.setNoImage(for: articleURL)
                return nil
            }
        }
    }

    /// Extracts and caches the OpenGraph / Twitter Card image URL for an article.
    public func featuredImageURL(for articleURL: URL) async -> URL? {
        switch await featuredImageURLOutcome(for: articleURL) {
        case let .resolved(url):
            url
        case .cancelled:
            nil
        }
    }

    private func featuredImageURLOutcome(for articleURL: URL) async -> FetchOutcome<URL?> {
        if PreviewMemoryCache.isUnsupportedArticleURL(articleURL) {
            return .resolved(nil)
        }
        if let cached = urlCache[articleURL] {
            return .resolved(cached.imageURL)
        }
        if let existing = inFlightURL[articleURL] {
            return await existing.value
        }

        let task = Task<FetchOutcome<URL?>, Never> {
            await self.fetchAndParseImageURL(for: articleURL)
        }

        inFlightURL[articleURL] = task
        let outcome = await task.value
        inFlightURL[articleURL] = nil

        if case let .resolved(resolved) = outcome {
            storeURLCache(resolved, for: articleURL)
        }
        return outcome
    }

    private func storeURLCache(_ imageURL: URL?, for articleURL: URL) {
        if urlCache[articleURL] == nil {
            urlCacheOrder.append(articleURL)
        }
        urlCache[articleURL] = URLCacheEntry(imageURL: imageURL)
        while urlCacheOrder.count > maxURLEntries {
            let evicted = urlCacheOrder.removeFirst()
            urlCache.removeValue(forKey: evicted)
        }
    }

    private func fetchAndParseImageURL(for articleURL: URL) async -> FetchOutcome<URL?> {
        if Task.isCancelled { return .cancelled }

        if let http {
            let request = HTTPRequest(
                url: articleURL,
                headers: [
                    "Accept": "text/html,application/xhtml+xml;q=0.9,*/*;q=0.1",
                    "User-Agent": Self.userAgent,
                ]
            )
            do {
                let response = try await http.send(request)
                guard (200 ... 299).contains(response.statusCode), !response.data.isEmpty else {
                    return .resolved(nil)
                }
                if let contentType = response.header(named: "Content-Type")?.lowercased(),
                   !contentType.contains("html"), !contentType.contains("xml")
                {
                    return .resolved(nil)
                }
                let html = String(decoding: response.data.prefix(65536), as: UTF8.self)
                return .resolved(Self.extractFeaturedImageURL(
                    from: html,
                    baseURL: response.url ?? articleURL
                ))
            } catch is CancellationError {
                return .cancelled
            } catch let urlError as URLError where urlError.code == .cancelled {
                return .cancelled
            } catch {
                return Task.isCancelled ? .cancelled : .resolved(nil)
            }
        }

        // Fast streaming read: stop after 96 KB or as soon as `</head>` is encountered
        var urlRequest = URLRequest(url: articleURL)
        urlRequest.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.1", forHTTPHeaderField: "Accept")
        urlRequest.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        urlRequest.timeoutInterval = 5

        do {
            let (bytes, response) = try await session.bytes(for: urlRequest)
            guard let httpResp = response as? HTTPURLResponse,
                  (200 ... 299).contains(httpResp.statusCode)
            else {
                return .resolved(nil)
            }
            if let mime = httpResp.mimeType?.lowercased(), !mime.contains("html"), !mime.contains("xml") {
                return .resolved(nil)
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
            return .resolved(Self.extractFeaturedImageURL(from: html, baseURL: httpResp.url ?? articleURL))
        } catch is CancellationError {
            return .cancelled
        } catch let urlError as URLError where urlError.code == .cancelled {
            return .cancelled
        } catch {
            return Task.isCancelled ? .cancelled : .resolved(nil)
        }
    }

    private func downloadImageBytes(from imageURL: URL) async -> FetchOutcome<Data?> {
        if Task.isCancelled { return .cancelled }

        if let http {
            let request = HTTPRequest(url: imageURL, headers: ["User-Agent": Self.userAgent])
            do {
                let response = try await http.send(request)
                guard (200 ... 299).contains(response.statusCode),
                      !response.data.isEmpty,
                      response.data.count <= 6_000_000
                else {
                    return .resolved(nil)
                }
                if let contentType = response.header(named: "Content-Type")?.lowercased(),
                   !contentType.hasPrefix("image/") || contentType.contains("svg")
                {
                    return .resolved(nil)
                }
                return .resolved(response.data)
            } catch is CancellationError {
                return .cancelled
            } catch let urlError as URLError where urlError.code == .cancelled {
                return .cancelled
            } catch {
                return Task.isCancelled ? .cancelled : .resolved(nil)
            }
        }

        var req = URLRequest(url: imageURL)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 6
        do {
            let (data, response) = try await session.data(for: req)
            guard let httpResp = response as? HTTPURLResponse,
                  (200 ... 299).contains(httpResp.statusCode),
                  !data.isEmpty,
                  data.count <= 6_000_000
            else {
                return .resolved(nil)
            }
            if let mime = httpResp.mimeType?.lowercased(),
               !mime.hasPrefix("image/") || mime.contains("svg")
            {
                return .resolved(nil)
            }
            return .resolved(data)
        } catch is CancellationError {
            return .cancelled
        } catch let urlError as URLError where urlError.code == .cancelled {
            return .cancelled
        } catch {
            return Task.isCancelled ? .cancelled : .resolved(nil)
        }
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
