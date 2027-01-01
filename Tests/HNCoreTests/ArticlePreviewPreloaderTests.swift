import Foundation
import Testing
@testable import HNCore

private final class MockPreviewHTTP: HTTPClientProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var requestCounts: [URL: Int] = [:]
    private var activeCount = 0
    private var maxObservedConcurrency = 0
    private let handler: @Sendable (HTTPRequest) async throws -> HTTPResponse

    init(_ handler: @escaping @Sendable (HTTPRequest) async throws -> HTTPResponse) {
        self.handler = handler
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        lock.withLock {
            requestCounts[request.url, default: 0] += 1
            activeCount += 1
            if activeCount > maxObservedConcurrency {
                maxObservedConcurrency = activeCount
            }
        }

        defer {
            lock.withLock {
                activeCount -= 1
            }
        }

        return try await handler(request)
    }

    func count(for url: URL) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return requestCounts[url, default: 0]
    }

    func totalRequests() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return requestCounts.values.reduce(0, +)
    }

    func peakConcurrency() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return maxObservedConcurrency
    }
}

@Suite("ArticlePreviewFetcher Preloading & Synchronous Cache")
struct ArticlePreviewPreloaderTests {
    private static let samplePNGBytes = Data([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    ])

    @Test func preloadPopulatesSynchronousCacheForInstantFrameZeroHits() async throws {
        let articleURL = try #require(URL(string: "https://example.com/posts/swift-speed"))
        let imageURL = try #require(URL(string: "https://cdn.example.com/hero.png"))
        let html = """
        <html><head>
        <meta property="og:image" content="https://cdn.example.com/hero.png" />
        </head></html>
        """

        let mock = MockPreviewHTTP { req in
            if req.url == articleURL {
                return HTTPResponse(
                    statusCode: 200,
                    headers: ["Content-Type": "text/html; charset=utf-8"],
                    data: Data(html.utf8),
                    url: articleURL
                )
            }
            if req.url == imageURL {
                return HTTPResponse(
                    statusCode: 200,
                    headers: ["Content-Type": "image/png"],
                    data: Self.samplePNGBytes,
                    url: imageURL
                )
            }
            return HTTPResponse(statusCode: 404)
        }

        let fetcher = ArticlePreviewFetcher(http: mock)

        // Before preloading, synchronous cache reports .pending
        #expect(fetcher.cachedState(for: articleURL) == .pending)
        #expect(fetcher.cachedImageData(for: articleURL) == nil)

        actor CallbackRecorder {
            var urls: [URL] = []
            func record(_ url: URL) { urls.append(url) }
            func snapshot() -> [URL] { urls }
        }
        let recorder = CallbackRecorder()

        await fetcher.preload(urls: [articleURL], maxConcurrent: 4) { url, data in
            if data == Self.samplePNGBytes {
                await recorder.record(url)
            }
        }

        // Synchronous lookup hits immediately without actor hop
        #expect(fetcher.cachedState(for: articleURL) == .imageData(Self.samplePNGBytes))
        #expect(fetcher.cachedImageData(for: articleURL) == Self.samplePNGBytes)
        #expect(await recorder.snapshot() == [articleURL])

        // Subsequent reads and preloads hit memory cache without extra network requests
        let cachedData = await fetcher.featuredImageData(for: articleURL)
        #expect(cachedData == Self.samplePNGBytes)
        await fetcher.preload(urls: [articleURL], maxConcurrent: 4)
        #expect(mock.count(for: articleURL) == 1)
        #expect(mock.count(for: imageURL) == 1)
    }

    @Test func negativeCachingPreventsRepeatedRequestsForArticlesWithoutImages() async throws {
        let plainArticle = try #require(URL(string: "https://blog.example.com/plain-text"))
        let brokenImageArticle = try #require(URL(string: "https://blog.example.com/broken-img"))
        let brokenImageURL = try #require(URL(string: "https://cdn.example.com/missing.jpg"))
        let pdfURL = try #require(URL(string: "https://arxiv.org/pdf/2501.00001.pdf"))

        let mock = MockPreviewHTTP { req in
            if req.url == plainArticle {
                return HTTPResponse(
                    statusCode: 200,
                    headers: ["Content-Type": "text/html"],
                    data: Data("<html><head><title>No OG image</title></head></html>".utf8),
                    url: plainArticle
                )
            }
            if req.url == brokenImageArticle {
                let html = #"<meta property="og:image" content="https://cdn.example.com/missing.jpg">"#
                return HTTPResponse(
                    statusCode: 200,
                    headers: ["Content-Type": "text/html"],
                    data: Data(html.utf8),
                    url: brokenImageArticle
                )
            }
            if req.url == brokenImageURL {
                return HTTPResponse(statusCode: 404)
            }
            return HTTPResponse(statusCode: 404)
        }

        let fetcher = ArticlePreviewFetcher(http: mock)

        // Obvious non-HTML files resolve synchronously to .noImage with zero network traffic
        #expect(fetcher.cachedState(for: pdfURL) == .noImage)

        await fetcher.preload(urls: [plainArticle, brokenImageArticle, pdfURL], maxConcurrent: 4)

        #expect(fetcher.cachedState(for: plainArticle) == .noImage)
        #expect(fetcher.cachedState(for: brokenImageArticle) == .noImage)
        #expect(mock.count(for: pdfURL) == 0)
        #expect(mock.count(for: plainArticle) == 1)
        #expect(mock.count(for: brokenImageArticle) == 1)
        #expect(mock.count(for: brokenImageURL) == 1)

        // Re-fetching or re-preloading hits synchronous negative cache without touching network
        #expect(await fetcher.featuredImageData(for: plainArticle) == nil)
        #expect(await fetcher.featuredImageData(for: brokenImageArticle) == nil)
        await fetcher.preload(urls: [plainArticle, brokenImageArticle, pdfURL], maxConcurrent: 4)
        #expect(mock.count(for: plainArticle) == 1)
        #expect(mock.count(for: brokenImageArticle) == 1)
        #expect(mock.count(for: brokenImageURL) == 1)
    }

    @Test func markImageInvalidTransitionsCachedBytesToNegativeState() async throws {
        let articleURL = try #require(URL(string: "https://example.com/corrupt"))
        let imageURL = try #require(URL(string: "https://cdn.example.com/corrupt.jpg"))

        let mock = MockPreviewHTTP { req in
            if req.url == articleURL {
                let html = #"<meta property="og:image" content="https://cdn.example.com/corrupt.jpg">"#
                return HTTPResponse(statusCode: 200, data: Data(html.utf8), url: articleURL)
            }
            if req.url == imageURL {
                return HTTPResponse(
                    statusCode: 200,
                    headers: ["Content-Type": "image/jpeg"],
                    data: Data("not-actually-an-image".utf8),
                    url: imageURL
                )
            }
            return HTTPResponse(statusCode: 404)
        }

        let fetcher = ArticlePreviewFetcher(http: mock)
        _ = await fetcher.featuredImageData(for: articleURL)
        #expect(fetcher.cachedImageData(for: articleURL) != nil)

        // UI decoder rejects invalid bytes and marks the URL invalid synchronously
        fetcher.markImageInvalid(for: articleURL)
        #expect(fetcher.cachedState(for: articleURL) == .noImage)
        #expect(fetcher.cachedImageData(for: articleURL) == nil)
        #expect(await fetcher.featuredImageData(for: articleURL) == nil)
        #expect(mock.count(for: articleURL) == 1)
    }

    @Test func lookaheadPreloadRespectsBoundedConcurrencyAndDeduplicates() async throws {
        let urls = try (0 ..< 10).map { idx in
            try #require(URL(string: "https://example.com/story-\(idx)"))
        }

        let mock = MockPreviewHTTP { req in
            try await Task.sleep(for: .milliseconds(20))
            if req.url.path.hasPrefix("/story-") {
                let id = req.url.path.replacingOccurrences(of: "/story-", with: "")
                let html = #"<meta property="og:image" content="https://cdn.example.com/img-\#(id).png">"#
                return HTTPResponse(statusCode: 200, data: Data(html.utf8), url: req.url)
            }
            return HTTPResponse(
                statusCode: 200,
                headers: ["Content-Type": "image/png"],
                data: Self.samplePNGBytes,
                url: req.url
            )
        }

        let fetcher = ArticlePreviewFetcher(http: mock)
        let duplicated = urls + [urls[0], urls[1], urls[2]]

        await fetcher.preload(urls: duplicated, maxConcurrent: 3)

        #expect(mock.peakConcurrency() <= 3)
        #expect(mock.peakConcurrency() >= 2)
        for url in urls {
            #expect(fetcher.cachedState(for: url) == .imageData(Self.samplePNGBytes))
            #expect(mock.count(for: url) == 1)
        }
    }

    @Test func cancelledPreloadDoesNotPoisonNegativeCache() async throws {
        let slowURL = try #require(URL(string: "https://slow.example.com/article"))
        let mock = MockPreviewHTTP { req in
            if req.url == slowURL {
                try await Task.sleep(for: .milliseconds(200))
                let html = #"<meta property="og:image" content="https://cdn.example.com/ok.png">"#
                return HTTPResponse(statusCode: 200, data: Data(html.utf8), url: slowURL)
            }
            return HTTPResponse(statusCode: 200, data: Self.samplePNGBytes, url: req.url)
        }

        let fetcher = ArticlePreviewFetcher(http: mock)
        let task = Task {
            await fetcher.preload(urls: [slowURL], maxConcurrent: 2)
        }
        try await Task.sleep(for: .milliseconds(15))
        task.cancel()
        await task.value

        // Cancelled before completion must never leave a false .noImage entry
        #expect(fetcher.cachedState(for: slowURL) != .noImage)
    }
}
