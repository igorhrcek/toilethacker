import Foundation
import Testing
@testable import HNCore

private final class URLRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(url: String, headers: [String: String])] = []

    func record(_ request: HTTPRequest) {
        lock.lock()
        entries.append((request.url.absoluteString, request.headers))
        lock.unlock()
    }

    func snapshot() -> [(url: String, headers: [String: String])] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }
}

private final class CounterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }

    func current() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class AsyncMockHTTPClient: HTTPClientProtocol, @unchecked Sendable {
    let handler: @Sendable (HTTPRequest) async throws -> HTTPResponse

    init(_ handler: @escaping @Sendable (HTTPRequest) async throws -> HTTPResponse) {
        self.handler = handler
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        try await handler(request)
    }
}

@Suite("Thread Loading Speed & Racing")
struct ThreadSpeedTests {
    @Test func smallThreadFirebaseFastPathBeatsSlowAlgolia() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let story = HNItem(
            id: 700,
            kind: .story,
            author: "op",
            time: Date(timeIntervalSince1970: 1_700_000_000),
            title: "Small Story",
            score: 42,
            descendants: 5,
            kids: [701, 702, 703]
        )

        let mock = AsyncMockHTTPClient { req in
            let url = req.url.absoluteString
            if url.contains("hn.algolia.com/api/v1/items/700") {
                try? await Task.sleep(for: .milliseconds(2500))
                return HTTPResponse(statusCode: 500)
            }
            if url.contains("firebaseio.com/v0/item/700.json") {
                let json = """
                { "id": 700, "type": "story", "by": "op", "time": 1700000000,
                  "title": "Small Story", "score": 45, "descendants": 5, "kids": [701, 702, 703] }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("firebaseio.com/v0/item/701.json") {
                let json = """
                { "id": 701, "type": "comment", "by": "a", "time": 1700000010,
                  "text": "First", "parent": 700, "kids": [704] }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("firebaseio.com/v0/item/702.json") {
                let json = """
                { "id": 702, "type": "comment", "by": "b", "time": 1700000020,
                  "dead": true, "parent": 700, "kids": [705] }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("firebaseio.com/v0/item/703.json") {
                let json = """
                { "id": 703, "type": "comment", "by": "c", "time": 1700000030,
                  "text": "Third", "parent": 700 }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("firebaseio.com/v0/item/704.json") {
                let json = """
                { "id": 704, "type": "comment", "by": "d", "time": 1700000040,
                  "text": "Reply to first", "parent": 701 }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("firebaseio.com/v0/item/705.json") {
                let json = """
                { "id": 705, "type": "comment", "by": "e", "time": 1700000050,
                  "text": "Live reply under flagged", "parent": 702 }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            return HTTPResponse(statusCode: 404)
        }

        let repo = HNRepository(http: mock, sessionStore: InMemorySessionStore(), store: store)
        let start = Date()
        var latest: HNItem?
        for try await item in repo.loadThreadStream(itemID: 700, knownStory: story, forceRefresh: true) {
            latest = item
        }
        let elapsedMs = Date().timeIntervalSince(start) * 1000

        let resolved = try #require(latest)
        #expect(elapsedMs < 350)
        #expect(resolved.score == 45)
        #expect(resolved.children.map(\.id) == [701, 702, 703])
        #expect(resolved.children[0].children.map(\.id) == [704])
        #expect(resolved.children[1].isDead == true)
        #expect(resolved.children[1].children.map(\.id) == [705])
        #expect(resolved.children[1].children[0].text == "Live reply under flagged")
    }

    @Test func algoliaFirstPaintDoesNotWaitForSlowWebThenReconciles() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let webHTML = """
        <html><body>
          <tr class="athing comtr" id="801"><td>
            <td class="ind" indent="0"></td>
            <span class="comhead"><a href="user?id=alice">alice</a>
              <span class="age" title="2026-12-31T10:00:00 1798711200"></span></span>
            <div class="comment"><div class="commtext c00">Live web comment</div></div>
          </td></tr>
          <tr class="athing comtr" id="802"><td>
            <td class="ind" indent="0"></td>
            <span class="comhead"><a href="user?id=bob">bob</a>
              <span class="age" title="2026-12-31T10:01:00 1798711260"></span></span>
            <div class="comment"><span class="commtext">[flagged]</span></div>
          </td></tr>
          <tr class="athing comtr" id="803"><td>
            <td class="ind" indent="1"></td>
            <span class="comhead"><a href="user?id=carol">carol</a>
              <span class="age" title="2026-12-31T10:02:00 1798711320"></span></span>
            <div class="comment"><div class="commtext c00">Nested under flagged</div></div>
          </td></tr>
        </body></html>
        """

        let mock = AsyncMockHTTPClient { req in
            let url = req.url.absoluteString
            if url.contains("hn.algolia.com/api/v1/items/800") {
                try? await Task.sleep(for: .milliseconds(10))
                let json = """
                {
                  "id": 800, "created_at_i": 1700000000, "type": "story",
                  "author": "op", "title": "Large Story", "points": 200,
                  "children": [
                    { "id": 801, "created_at_i": 1700000010, "type": "comment",
                      "author": "alice", "text": "Algolia comment", "parent_id": 800, "children": [] }
                  ]
                }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("news.ycombinator.com/item?id=800") {
                try? await Task.sleep(for: .milliseconds(350))
                return HTTPResponse(statusCode: 200, data: Data(webHTML.utf8))
            }
            if url.contains("firebaseio.com/v0/item/800.json") {
                try? await Task.sleep(for: .milliseconds(30))
                let json = """
                { "id": 800, "type": "story", "by": "op", "time": 1700000000,
                  "title": "Large Story", "score": 210, "descendants": 80, "kids": [801, 802] }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            return HTTPResponse(statusCode: 404)
        }

        let story = HNItem(
            id: 800,
            kind: .story,
            author: "op",
            title: "Large Story",
            score: 200,
            descendants: 80
        )
        let repo = HNRepository(http: mock, sessionStore: InMemorySessionStore(), store: store)
        let start = Date()
        var emissions: [(ms: Double, item: HNItem)] = []
        for try await item in repo.loadThreadStream(itemID: 800, knownStory: story, forceRefresh: true) {
            emissions.append((Date().timeIntervalSince(start) * 1000, item))
        }

        #expect(emissions.count >= 2)
        #expect(emissions[0].ms < 180)
        #expect(emissions[0].item.children.map(\.id) == [801])

        let final = try #require(emissions.last?.item)
        #expect(final.children.map(\.id) == [801, 802])
        #expect(final.children[1].children.map(\.id) == [803])
    }

    @Test func webFirstPaintWithoutMorePagesCancelsSlowAlgolia() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let webHTML = """
        <html><body>
          <tr class="athing comtr" id="901"><td>
            <td class="ind" indent="0"></td>
            <span class="comhead"><a href="user?id=alice">alice</a>
              <span class="age" title="2026-12-31T10:00:00 1798711200"></span></span>
            <div class="comment"><div class="commtext c00">Fast single-page web comment</div></div>
          </td></tr>
        </body></html>
        """

        let mock = AsyncMockHTTPClient { req in
            let url = req.url.absoluteString
            if url.contains("news.ycombinator.com/item?id=900") {
                try? await Task.sleep(for: .milliseconds(10))
                return HTTPResponse(statusCode: 200, data: Data(webHTML.utf8))
            }
            if url.contains("hn.algolia.com/api/v1/items/900") {
                try? await Task.sleep(for: .milliseconds(2500))
                return HTTPResponse(statusCode: 500)
            }
            if url.contains("firebaseio.com/v0/item/900.json") {
                try? await Task.sleep(for: .milliseconds(15))
                let json = """
                { "id": 900, "type": "story", "by": "op", "time": 1700000000,
                  "title": "Single Page Web", "score": 99, "descendants": 40, "kids": [901] }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            return HTTPResponse(statusCode: 404)
        }

        let story = HNItem(
            id: 900,
            kind: .story,
            author: "op",
            title: "Single Page Web",
            score: 99,
            descendants: 40
        )
        let repo = HNRepository(http: mock, sessionStore: InMemorySessionStore(), store: store)
        let start = Date()
        let result = try await repo.loadThread(itemID: 900, knownStory: story, forceRefresh: true)
        let elapsedMs = Date().timeIntervalSince(start) * 1000

        #expect(elapsedMs < 300)
        #expect(result.children.map(\.id) == [901])
        #expect(result.children[0].text == "Fast single-page web comment")
    }

    @Test func fetchWebThreadCommentsOmitsCookieAndEnforcesRateLimitCooldown() async throws {
        let sessionStore = InMemorySessionStore()
        try sessionStore.saveSession(HNSession(username: "alice", cookieValue: "secret&cookie"))

        let recorder = URLRecorder()
        let callCount = CounterBox()
        let mock = AsyncMockHTTPClient { req in
            recorder.record(req)
            _ = callCount.increment()
            let html = "<html><body>Sorry, we're not able to serve your requests this quickly.</body></html>"
            return HTTPResponse(statusCode: 200, data: Data(html.utf8))
        }

        let client = HNWebClient(http: mock, sessionStore: sessionStore)

        do {
            _ = try await client.fetchWebThreadComments(itemID: 12345)
            Issue.record("Expected rateLimited error on first call")
        } catch let HNError.rateLimited(msg) {
            #expect(!msg.isEmpty)
        }

        let callsAfterFirst = callCount.current()
        #expect(callsAfterFirst == 1)

        // Second call must fail immediately from cooldown without hitting HTTP again.
        do {
            _ = try await client.fetchWebThreadComments(itemID: 12345)
            Issue.record("Expected rateLimited error from cooldown")
        } catch HNError.rateLimited {
            // Expected
        }
        #expect(callCount.current() == 1)

        // Verify Cookie header was never sent on public thread read.
        let recorded = recorder.snapshot()
        #expect(recorded.count == 1)
        let hasCookieHeader = recorded[0].headers.keys.contains { $0.lowercased() == "cookie" }
        #expect(hasCookieHeader == false)
    }

    @Test func prefetchThreadsNeverHitsHNWebAndWarmsCache() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let recorder = URLRecorder()

        let mock = AsyncMockHTTPClient { req in
            recorder.record(req)
            let url = req.url.absoluteString
            if url.contains("firebaseio.com/v0/item/1100.json") {
                let json = """
                { "id": 1100, "type": "story", "by": "op", "time": 1700000000,
                  "title": "Small Prefetch", "score": 15, "descendants": 1, "kids": [1101] }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("firebaseio.com/v0/item/1101.json") {
                let json = """
                { "id": 1101, "type": "comment", "by": "a", "time": 1700000010,
                  "text": "Warm comment", "parent": 1100 }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("hn.algolia.com/api/v1/items/1200") {
                let json = """
                { "id": 1200, "created_at_i": 1700000000, "type": "story",
                  "author": "op", "title": "Large Prefetch", "points": 300,
                  "children": [
                    { "id": 1201, "created_at_i": 1700000010, "type": "comment",
                      "author": "b", "text": "Warm algolia comment", "parent_id": 1200, "children": [] }
                  ] }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            return HTTPResponse(statusCode: 404)
        }

        let smallStory = HNItem(
            id: 1100,
            kind: .story,
            author: "op",
            title: "Small Prefetch",
            score: 15,
            descendants: 1,
            kids: [1101]
        )
        let largeStory = HNItem(
            id: 1200,
            kind: .story,
            author: "op",
            title: "Large Prefetch",
            score: 300,
            descendants: 120
        )

        let repo = HNRepository(http: mock, sessionStore: InMemorySessionStore(), store: store)
        await repo.prefetchThreads(for: [smallStory, largeStory], maxCount: 2)

        let hitWeb = recorder.snapshot().contains { $0.url.contains("news.ycombinator.com") }
        #expect(hitWeb == false)

        let start = Date()
        let cachedSmall = try await repo.loadThread(itemID: 1100, knownStory: smallStory, forceRefresh: false)
        let cachedLarge = try await repo.loadThread(itemID: 1200, knownStory: largeStory, forceRefresh: false)
        let elapsedMs = Date().timeIntervalSince(start) * 1000

        #expect(elapsedMs < 50)
        #expect(cachedSmall.children.map(\.id) == [1101])
        #expect(cachedLarge.children.map(\.id) == [1201])
    }

    @Test func zeroCommentStoryReturnsImmediatelyFromFirebase() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let mock = AsyncMockHTTPClient { req in
            let url = req.url.absoluteString
            if url.contains("firebaseio.com/v0/item/1300.json") {
                let json = """
                { "id": 1300, "type": "story", "by": "op", "time": 1700000000,
                  "title": "Quiet Story", "score": 5, "descendants": 0, "kids": [] }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            try? await Task.sleep(for: .milliseconds(2500))
            return HTTPResponse(statusCode: 500)
        }

        let story = HNItem(
            id: 1300,
            kind: .story,
            author: "op",
            title: "Quiet Story",
            score: 5,
            descendants: 0
        )
        let repo = HNRepository(http: mock, sessionStore: InMemorySessionStore(), store: store)
        let start = Date()
        let result = try await repo.loadThread(itemID: 1300, knownStory: story, forceRefresh: true)
        let elapsedMs = Date().timeIntervalSince(start) * 1000

        #expect(elapsedMs < 250)
        #expect(result.children.isEmpty)
        #expect(result.descendants == 0)
    }

    @Test func plainTextFromBlocksMatchesPlainTextFromHTML() {
        let html = """
        Hello <i>world</i> &amp; friends.<p>&gt; Quoted line with <code>let x = 1</code>
        <p>Link: <a href="https://example.com">Example</a><pre><code>func hi() {\n  print(1)\n}</code></pre>
        """
        let blocks = HNHTMLParser.parse(html)
        #expect(HNHTMLParser.plainText(from: blocks) == HNHTMLParser.plainText(from: html))
    }

    @Test func parseWebThreadCommentsHandles1000CommentsLinearly() {
        var html = "<html><body><table class=\"comment-tree\">"
        html.reserveCapacity(1_600_000)
        let bodyPadding = String(
            repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit. ",
            count: 20
        )
        for index in 0 ..< 1000 {
            let depth = index % 4 == 0 ? 0 : (index % 4)
            let id = 20000 + index
            html.append("""
            <tr class="athing comtr" id="\(id)"><td>
              <td class="ind" indent="\(depth)"></td>
              <span class="comhead"><a href="user?id=u\(index)">u\(index)</a>
                <span class="age" title="2026-12-31T10:00:00 1798711200"></span></span>
              <div class="comment"><div class="commtext c00">Comment \(index): \(bodyPadding)</div></div>
            </td></tr>
            """)
        }
        html.append("</table></body></html>")

        let start = Date()
        let result = HNPageParser.parseWebThreadComments(fromHTML: html, storyID: 19999)
        let elapsedMs = Date().timeIntervalSince(start) * 1000

        func countAll(_ items: [HNItem]) -> Int {
            items.reduce(0) { $0 + 1 + countAll($1.children) }
        }

        #expect(result.hasMorePages == false)
        #expect(countAll(result.comments) == 1000)
        #expect(result.comments.count == 250)
        #expect(elapsedMs < 500, "Expected 1,000 comments to parse under 500ms, got \(Int(elapsedMs))ms")
    }

    @Test func deepLinkedStoryEmitsFirebaseHeaderImmediatelyBeforeCommentsArrive() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let webHTML = """
        <html><body>
          <tr class="athing comtr" id="1402"><td>
            <td class="ind" indent="0"></td>
            <span class="comhead"><a href="user?id=bob">bob</a>
              <span class="age" title="2026-12-31T10:01:00 1798711260"></span></span>
            <div class="comment"><div class="commtext c00">Web comment</div></div>
          </td></tr>
        </body></html>
        """

        let mock = AsyncMockHTTPClient { req in
            let url = req.url.absoluteString
            if url.contains("firebaseio.com/v0/item/1400.json") {
                try? await Task.sleep(for: .milliseconds(15))
                let json = """
                { "id": 1400, "type": "story", "by": "op", "time": 1700000000,
                  "title": "Deep Link Story", "url": "https://example.com/post",
                  "score": 180, "descendants": 50, "kids": [1401, 1402] }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("hn.algolia.com/api/v1/items/1400") {
                try? await Task.sleep(for: .milliseconds(150))
                let json = """
                {
                  "id": 1400, "created_at_i": 1700000000, "type": "story",
                  "author": "op", "title": "Deep Link Story", "points": 180,
                  "children": [
                    { "id": 1401, "created_at_i": 1700000010, "type": "comment",
                      "author": "alice", "text": "Algolia comment", "parent_id": 1400, "children": [] }
                  ]
                }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if url.contains("news.ycombinator.com/item?id=1400") {
                try? await Task.sleep(for: .milliseconds(300))
                return HTTPResponse(statusCode: 200, data: Data(webHTML.utf8))
            }
            return HTTPResponse(statusCode: 404)
        }

        let repo = HNRepository(http: mock, sessionStore: InMemorySessionStore(), store: store)
        let start = Date()
        var emissions: [(ms: Double, item: HNItem)] = []
        for try await item in repo.loadThreadStream(itemID: 1400, knownStory: nil, forceRefresh: true) {
            emissions.append((Date().timeIntervalSince(start) * 1000, item))
        }

        #expect(emissions.count == 3)
        #expect(emissions[0].ms < 100)
        #expect(emissions[0].item.title == "Deep Link Story")
        #expect(emissions[0].item.children.isEmpty)
        #expect(emissions[1].item.children.map(\.id) == [1401])
        #expect(emissions[2].item.children.map(\.id) == [1402])

        let cached = try #require(await repo.cachedThread(itemID: 1400))
        #expect(cached.children.map(\.id) == [1402])
    }
}
