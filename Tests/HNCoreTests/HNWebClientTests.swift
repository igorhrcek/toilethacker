import Foundation
import Testing
@testable import HNCore

/// Deterministic mock HTTP transport for verifying all HN Web, Firebase, and Algolia flows.
final class MockHTTPClient: HTTPClientProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [HTTPRequest] = []
    private let handler: @Sendable (HTTPRequest) throws -> HTTPResponse

    init(handler: @escaping @Sendable (HTTPRequest) throws -> HTTPResponse) {
        self.handler = handler
    }

    var requests: [HTTPRequest] {
        lock.withLock { recorded }
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        lock.withLock { recorded.append(request) }
        return try handler(request)
    }
}

@Suite("HNWebClient Auth & Write Actions")
struct HNWebClientTests {
    @Test func signInSuccessPersistsSessionCookie() async throws {
        let store = InMemorySessionStore()
        let mock = MockHTTPClient { req in
            #expect(req.method == .post)
            #expect(req.followRedirects == false)
            let body = String(decoding: req.body ?? Data(), as: UTF8.self)
            #expect(body.contains("acct=alice"))
            #expect(body.contains("pw=supersecret"))
            return HTTPResponse(
                statusCode: 302,
                headers: [
                    "Location": "news",
                    "Set-Cookie": "user=alice&tok12345; path=/; HttpOnly",
                ]
            )
        }

        let client = HNWebClient(http: mock, sessionStore: store)
        let session = try await client.signIn(username: "alice", password: "supersecret")

        #expect(session.username == "alice")
        #expect(session.cookieValue == "alice&tok12345")
        #expect(try store.loadSession() == session)
    }

    @Test func signInBadCredentialsThrowsAndLeavesSessionEmpty() async throws {
        let store = InMemorySessionStore()
        let mock = MockHTTPClient { _ in
            HTTPResponse(statusCode: 200, data: Data("<html><body>Bad login.</body></html>".utf8))
        }
        let client = HNWebClient(http: mock, sessionStore: store)

        await #expect(throws: HNError.invalidCredentials) {
            try await client.signIn(username: "alice", password: "wrong")
        }
        #expect(try store.loadSession() == nil)
    }

    @Test func signUpValidatesInputsAndSubmitsCreatingFlag() async throws {
        let store = InMemorySessionStore()
        let mock = MockHTTPClient { req in
            let body = String(decoding: req.body ?? Data(), as: UTF8.self)
            #expect(body.contains("creating=t"))
            #expect(body.contains("acct=new_user99"))
            return HTTPResponse(
                statusCode: 302,
                headers: ["Set-Cookie": "user=new_user99&freshcookie; path=/"]
            )
        }
        let client = HNWebClient(http: mock, sessionStore: store)

        // Short password rejected locally before network
        await #expect(throws: HNError.invalidAccountInput("Password must be at least 8 characters long.")) {
            try await client.signUp(username: "validuser", password: "short")
        }
        #expect(mock.requests.isEmpty)

        // Valid registration succeeds
        let session = try await client.signUp(username: "new_user99", password: "password123")
        #expect(session.username == "new_user99")
        #expect(try store.loadSession()?.cookieValue == "new_user99&freshcookie")
    }

    @Test func submitStoryExtractsFnidAndPostsToR() async throws {
        let store = InMemorySessionStore(initial: HNSession(username: "alice", cookieValue: "alice&tok"))
        let mock = MockHTTPClient { req in
            if req.url.path == "/submit" {
                #expect(req.headers["Cookie"] == "user=alice&tok")
                let html = """
                <form method="post" action="/r">
                  <input type="hidden" name="fnid" value="FNID_TOKEN_99">
                  <input type="hidden" name="fnop" value="submit-page">
                </form>
                """
                return HTTPResponse(statusCode: 200, data: Data(html.utf8))
            }
            if req.url.path == "/r" {
                let body = String(decoding: req.body ?? Data(), as: UTF8.self)
                #expect(body.contains("fnid=FNID_TOKEN_99"))
                #expect(body.contains("fnop=submit-page"))
                #expect(body.contains("title=Show+HN%3A+Fast+iOS+Reader"))
                #expect(body.contains("url=https%3A%2F%2Fexample.com"))
                return HTTPResponse(statusCode: 302, headers: ["Location": "item?id=555001"])
            }
            return HTTPResponse(statusCode: 404)
        }

        let client = HNWebClient(http: mock, sessionStore: store)
        let newID = try await client.submitStory(
            title: "Show HN: Fast iOS Reader",
            urlString: "https://example.com",
            text: nil
        )
        #expect(newID == 555_001)
    }

    @Test func postCommentExtractsHmacAndSubmitsComment() async throws {
        let store = InMemorySessionStore(initial: HNSession(username: "alice", cookieValue: "alice&tok"))
        let mock = MockHTTPClient { req in
            if req.url.path == "/item" {
                let html = """
                <form method="post" action="comment">
                  <input type="hidden" name="parent" value="12345">
                  <input type="hidden" name="goto" value="item?id=12345">
                  <input type="hidden" name="hmac" value="HMAC_SECRET_42">
                </form>
                """
                return HTTPResponse(statusCode: 200, data: Data(html.utf8))
            }
            if req.url.path == "/comment" {
                let body = String(decoding: req.body ?? Data(), as: UTF8.self)
                #expect(body.contains("parent=12345"))
                #expect(body.contains("hmac=HMAC_SECRET_42"))
                #expect(body.contains("text=Great+post%21"))
                return HTTPResponse(statusCode: 302, headers: ["Location": "item?id=12345"])
            }
            return HTTPResponse(statusCode: 404)
        }

        let client = HNWebClient(http: mock, sessionStore: store)
        try await client.postComment(parentID: 12345, text: "Great post!")
        #expect(mock.requests.count == 2)
    }

    @Test func upvoteAndEditAndDeleteFlowsWork() async throws {
        let store = InMemorySessionStore(initial: HNSession(username: "alice", cookieValue: "alice&tok"))
        let mock = MockHTTPClient { req in
            switch req.url.path {
            case "/item":
                return HTTPResponse(
                    statusCode: 200,
                    data: Data(#"<a href="vote?id=777&amp;how=up&amp;auth=deadbeef">up</a>"#.utf8)
                )
            case "/vote":
                #expect(req.url.query?.contains("auth=deadbeef") == true)
                #expect(req.url.query?.contains("how=up") == true)
                return HTTPResponse(statusCode: 302)
            case "/edit":
                return HTTPResponse(
                    statusCode: 200,
                    data: Data(#"<input type="hidden" name="hmac" value="edit_hmac">"#.utf8)
                )
            case "/xedit":
                let body = String(decoding: req.body ?? Data(), as: UTF8.self)
                #expect(body.contains("hmac=edit_hmac"))
                #expect(body.contains("text=Updated+comment"))
                return HTTPResponse(statusCode: 302)
            case "/delete-confirm":
                return HTTPResponse(
                    statusCode: 200,
                    data: Data(#"<input type="hidden" name="hmac" value="del_hmac">"#.utf8)
                )
            case "/xdelete":
                let body = String(decoding: req.body ?? Data(), as: UTF8.self)
                #expect(body.contains("hmac=del_hmac"))
                #expect(body.contains("d=Yes"))
                return HTTPResponse(statusCode: 302)
            default:
                return HTTPResponse(statusCode: 404)
            }
        }

        let client = HNWebClient(http: mock, sessionStore: store)
        try await client.vote(itemID: 777, direction: .up)
        try await client.editItem(itemID: 777, newText: "Updated comment")
        try await client.deleteItem(itemID: 777)
        #expect(mock.requests.count == 6)
    }

    @Test func unauthenticatedActionsThrowNotAuthenticated() async {
        let store = InMemorySessionStore()
        let mock = MockHTTPClient { _ in HTTPResponse(statusCode: 200) }
        let client = HNWebClient(http: mock, sessionStore: store)

        await #expect(throws: HNError.notAuthenticated) {
            try await client.vote(itemID: 1, direction: .up)
        }
        await #expect(throws: HNError.notAuthenticated) {
            try await client.postComment(parentID: 1, text: "Hello")
        }
        await #expect(throws: HNError.notAuthenticated) {
            try await client.submitStory(title: "Test", urlString: "https://example.com", text: nil)
        }
    }
}
