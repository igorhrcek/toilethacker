import Foundation

/// Full-featured authenticated client for `news.ycombinator.com`.
/// Handles Sign In, Sign Up, Sign Out, Story Submission, Commenting/Replying,
/// Editing/Deleting comments, Upvoting/Unvoting, Favoriting, Hiding, Flagging,
/// and web-only feeds (`active`, `classic`, `pool`, user favorites/upvoted).
public actor HNWebClient {
    public enum VoteDirection: String, Sendable {
        case up
        case unvote = "un"
    }

    public static let baseURL = URL(string: "https://news.ycombinator.com")!

    private let http: HTTPClientProtocol
    private let sessionStore: SessionStore
    private var rateLimitCooldownUntil: Date?

    public init(http: HTTPClientProtocol, sessionStore: SessionStore) {
        self.http = http
        self.sessionStore = sessionStore
    }

    // MARK: - Session Management

    public func currentSession() -> HNSession? {
        try? sessionStore.loadSession()
    }

    /// Validates username and password against Hacker News's registration constraints.
    public static func validateRegistration(username: String, password: String) throws {
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedUser.count >= 2, trimmedUser.count <= 15 else {
            throw HNError.invalidAccountInput("Username must be between 2 and 15 characters.")
        }
        let validUsername = trimmedUser.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil
        guard validUsername else {
            throw HNError
                .invalidAccountInput("Username can only contain letters, digits, dashes, and underscores.")
        }
        guard password.count >= 8 else {
            throw HNError.invalidAccountInput("Password must be at least 8 characters long.")
        }
    }

    /// Signs into an existing Hacker News account via `POST /login` (`acct`, `pw`, `goto=news`).
    public func signIn(username: String, password: String) async throws -> HNSession {
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUser.isEmpty, !password.isEmpty else {
            throw HNError.invalidAccountInput("Enter both your username and password.")
        }

        let loginURL = Self.baseURL.appendingPathComponent("login")
        let request = HTTPRequest.formPost(
            url: loginURL,
            fields: [
                ("acct", trimmedUser),
                ("pw", password),
                ("goto", "news"),
            ],
            headers: ["Referer": loginURL.absoluteString],
            followRedirects: false
        )

        let response = try await http.send(request)
        if let cookie = HNPageParser.extractUserCookie(fromHeaders: response.headers) {
            let session = HNSession(username: trimmedUser, cookieValue: cookie)
            try sessionStore.saveSession(session)
            return session
        }

        if let detected = HNPageParser.detectError(inHTML: response.utf8String) {
            throw detected
        }
        throw HNError.invalidCredentials
    }

    /// Creates a new Hacker News account via `POST /login` (`creating=t`, `acct`, `pw`, `goto=news`).
    public func signUp(username: String, password: String) async throws -> HNSession {
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        try Self.validateRegistration(username: trimmedUser, password: password)

        let loginURL = Self.baseURL.appendingPathComponent("login")
        let request = HTTPRequest.formPost(
            url: loginURL,
            fields: [
                ("creating", "t"),
                ("acct", trimmedUser),
                ("pw", password),
                ("goto", "news"),
            ],
            headers: ["Referer": loginURL.absoluteString],
            followRedirects: false
        )

        let response = try await http.send(request)
        if let cookie = HNPageParser.extractUserCookie(fromHeaders: response.headers) {
            let session = HNSession(username: trimmedUser, cookieValue: cookie)
            try sessionStore.saveSession(session)
            return session
        }

        if let detected = HNPageParser.detectError(inHTML: response.utf8String) {
            throw detected
        }
        throw HNError.actionRejected("Could not create account. Please check your username and try again.")
    }

    public func signOut() throws {
        try sessionStore.clearSession()
    }

    // MARK: - Story Submission

    /// Submits a new story, Ask HN, or Show HN post to Hacker News.
    /// Returns the created item ID if HN redirects to the new item or newest page.
    @discardableResult
    public func submitStory(title: String, urlString: String?, text: String?) async throws -> Int? {
        let session = try requireSession()
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = (urlString ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanText = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanTitle.isEmpty else {
            throw HNError.invalidAccountInput("Title is required.")
        }
        guard cleanTitle.count <= 80 else {
            throw HNError.invalidAccountInput("Hacker News titles can be at most 80 characters.")
        }
        if cleanURL.isEmpty && cleanText.isEmpty {
            throw HNError.invalidAccountInput("Provide either a URL or body text.")
        }
        if !cleanURL.isEmpty {
            guard let parsed = URL(string: cleanURL),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "http" || scheme == "https"
            else {
                throw HNError.invalidAccountInput("URL must start with http:// or https://.")
            }
        }

        // Step 1: Fetch /submit to obtain fresh `fnid` and `fnop` continuation tokens.
        let submitURL = Self.baseURL.appendingPathComponent("submit")
        let pageResponse = try await http.send(HTTPRequest(
            url: submitURL,
            headers: authHeaders(for: session, referer: Self.baseURL.absoluteString)
        ))
        let html = pageResponse.utf8String
        if let err = HNPageParser.detectError(inHTML: html) {
            throw err
        }
        guard let fnid = HNPageParser.extractInputValue(named: "fnid", in: html) else {
            throw HNError.expiredToken
        }
        let fnop = HNPageParser.extractInputValue(named: "fnop", in: html) ?? "submit-page"

        // Step 2: POST /r with form fields.
        let postURL = Self.baseURL.appendingPathComponent("r")
        let postRequest = HTTPRequest.formPost(
            url: postURL,
            fields: [
                ("fnid", fnid),
                ("fnop", fnop),
                ("title", cleanTitle),
                ("url", cleanURL),
                ("text", cleanText),
            ],
            headers: authHeaders(for: session, referer: submitURL.absoluteString),
            followRedirects: false
        )

        let postResponse = try await http.send(postRequest)
        if (300 ..< 400).contains(postResponse.statusCode),
           let location = postResponse.header(named: "location")
        {
            if let redirectURL = URL(string: location, relativeTo: Self.baseURL),
               let id = HNURLUtilities.extractItemID(from: redirectURL)
            {
                return id
            }
            return nil
        }

        if let err = HNPageParser.detectError(inHTML: postResponse.utf8String) {
            throw err
        }
        guard (200 ..< 400).contains(postResponse.statusCode) else {
            throw HNError.httpStatus(postResponse.statusCode, nil)
        }
        return nil
    }

    // MARK: - Commenting, Replying, Editing, Deleting

    /// Posts a new top-level comment on a story or a reply to an existing comment.
    public func postComment(parentID: Int, text: String) async throws {
        let session = try requireSession()
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty else {
            throw HNError.invalidAccountInput("Comment cannot be empty.")
        }

        // Fetch /item?id=<parentID> (works for both stories and comments, and yields the `hmac` token).
        let itemURL = Self.baseURL.appendingPathComponent("item")
            .appending(queryItems: [URLQueryItem(name: "id", value: String(parentID))])
        let pageResponse = try await http.send(HTTPRequest(
            url: itemURL,
            headers: authHeaders(for: session, referer: Self.baseURL.absoluteString)
        ))
        var html = pageResponse.utf8String
        var hmac = HNPageParser.extractInputValue(named: "hmac", in: html)

        // Fallback to /reply?id=<parentID> when replying directly to a nested comment.
        if hmac == nil {
            let replyURL = Self.baseURL.appendingPathComponent("reply")
                .appending(queryItems: [URLQueryItem(name: "id", value: String(parentID))])
            let replyPage = try await http.send(HTTPRequest(
                url: replyURL,
                headers: authHeaders(for: session, referer: itemURL.absoluteString)
            ))
            html = replyPage.utf8String
            hmac = HNPageParser.extractInputValue(named: "hmac", in: html)
        }

        if let err = HNPageParser.detectError(inHTML: html) {
            throw err
        }
        guard let hmac else {
            throw HNError.expiredToken
        }

        let goto = HNPageParser.extractInputValue(named: "goto", in: html) ?? "item?id=\(parentID)"
        let commentURL = Self.baseURL.appendingPathComponent("comment")
        let postRequest = HTTPRequest.formPost(
            url: commentURL,
            fields: [
                ("parent", String(parentID)),
                ("goto", goto),
                ("hmac", hmac),
                ("text", cleanText),
            ],
            headers: authHeaders(for: session, referer: itemURL.absoluteString),
            followRedirects: false
        )

        let postResponse = try await http.send(postRequest)
        if (300 ..< 400).contains(postResponse.statusCode) {
            return
        }
        if let err = HNPageParser.detectError(inHTML: postResponse.utf8String) {
            throw err
        }
        guard (200 ..< 400).contains(postResponse.statusCode) else {
            throw HNError.httpStatus(postResponse.statusCode, nil)
        }
    }

    /// Edits an existing comment or text submission owned by the signed-in user.
    public func editItem(itemID: Int, newText: String) async throws {
        let session = try requireSession()
        let cleanText = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty else {
            throw HNError.invalidAccountInput("Edited text cannot be empty.")
        }

        let editPageURL = Self.baseURL.appendingPathComponent("edit")
            .appending(queryItems: [URLQueryItem(name: "id", value: String(itemID))])
        let pageResponse = try await http.send(HTTPRequest(
            url: editPageURL,
            headers: authHeaders(for: session, referer: Self.baseURL.absoluteString)
        ))
        let html = pageResponse.utf8String
        if let err = HNPageParser.detectError(inHTML: html) {
            throw err
        }
        guard let hmac = HNPageParser.extractInputValue(named: "hmac", in: html) else {
            throw HNError.actionRejected("This item can no longer be edited on Hacker News.")
        }

        let postURL = Self.baseURL.appendingPathComponent("xedit")
        let postRequest = HTTPRequest.formPost(
            url: postURL,
            fields: [
                ("id", String(itemID)),
                ("hmac", hmac),
                ("text", cleanText),
            ],
            headers: authHeaders(for: session, referer: editPageURL.absoluteString),
            followRedirects: false
        )
        let response = try await http.send(postRequest)
        if let err = HNPageParser.detectError(inHTML: response.utf8String) {
            throw err
        }
        guard (200 ..< 400).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
    }

    /// Deletes a comment owned by the signed-in user (within HN's deletion window).
    public func deleteItem(itemID: Int) async throws {
        let session = try requireSession()
        let confirmURL = Self.baseURL.appendingPathComponent("delete-confirm")
            .appending(queryItems: [URLQueryItem(name: "id", value: String(itemID))])
        let pageResponse = try await http.send(HTTPRequest(
            url: confirmURL,
            headers: authHeaders(for: session, referer: Self.baseURL.absoluteString)
        ))
        let html = pageResponse.utf8String
        if let err = HNPageParser.detectError(inHTML: html) {
            throw err
        }
        guard let hmac = HNPageParser.extractInputValue(named: "hmac", in: html) else {
            throw HNError.actionRejected("This item can no longer be deleted on Hacker News.")
        }

        let postURL = Self.baseURL.appendingPathComponent("xdelete")
        let postRequest = HTTPRequest.formPost(
            url: postURL,
            fields: [
                ("id", String(itemID)),
                ("hmac", hmac),
                ("d", "Yes"),
            ],
            headers: authHeaders(for: session, referer: confirmURL.absoluteString),
            followRedirects: false
        )
        let response = try await http.send(postRequest)
        if let err = HNPageParser.detectError(inHTML: response.utf8String) {
            throw err
        }
        guard (200 ..< 400).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
    }

    // MARK: - Voting, Favoriting, Hiding, Flagging

    public func vote(itemID: Int, direction: VoteDirection) async throws {
        let session = try requireSession()
        let itemURL = Self.baseURL.appendingPathComponent("item")
            .appending(queryItems: [URLQueryItem(name: "id", value: String(itemID))])
        let pageResponse = try await http.send(HTTPRequest(
            url: itemURL,
            headers: authHeaders(for: session, referer: Self.baseURL.absoluteString)
        ))
        let html = pageResponse.utf8String
        if let err = HNPageParser.detectError(inHTML: html) {
            throw err
        }
        guard let auth = HNPageParser.extractActionAuthToken(action: "vote", itemID: itemID, in: html) else {
            throw HNError.actionRejected("Vote link unavailable for item #\(itemID).")
        }

        let voteURL = Self.baseURL.appendingPathComponent("vote").appending(queryItems: [
            URLQueryItem(name: "id", value: String(itemID)),
            URLQueryItem(name: "how", value: direction.rawValue),
            URLQueryItem(name: "auth", value: auth),
        ])
        let voteResponse = try await http.send(HTTPRequest(
            url: voteURL,
            headers: authHeaders(for: session, referer: itemURL.absoluteString),
            followRedirects: false
        ))
        if let err = HNPageParser.detectError(inHTML: voteResponse.utf8String) {
            throw err
        }
        guard (200 ..< 400).contains(voteResponse.statusCode) else {
            throw HNError.httpStatus(voteResponse.statusCode, nil)
        }
    }

    public func setFavorite(itemID: Int, favorite: Bool) async throws {
        let session = try requireSession()
        let itemURL = Self.baseURL.appendingPathComponent("item")
            .appending(queryItems: [URLQueryItem(name: "id", value: String(itemID))])
        let pageResponse = try await http.send(HTTPRequest(
            url: itemURL,
            headers: authHeaders(for: session, referer: Self.baseURL.absoluteString)
        ))
        let html = pageResponse.utf8String
        guard let auth = HNPageParser.extractActionAuthToken(action: "fave", itemID: itemID, in: html) else {
            throw HNError.actionRejected("Favorite action unavailable for item #\(itemID).")
        }

        var items = [
            URLQueryItem(name: "id", value: String(itemID)),
            URLQueryItem(name: "auth", value: auth),
        ]
        if !favorite {
            items.append(URLQueryItem(name: "un", value: "t"))
        }
        let faveURL = Self.baseURL.appendingPathComponent("fave").appending(queryItems: items)
        let response = try await http.send(HTTPRequest(
            url: faveURL,
            headers: authHeaders(for: session, referer: itemURL.absoluteString),
            followRedirects: false
        ))
        if let err = HNPageParser.detectError(inHTML: response.utf8String) {
            throw err
        }
        guard (200 ..< 400).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
    }

    public func setHidden(itemID: Int, hidden: Bool) async throws {
        let session = try requireSession()
        let itemURL = Self.baseURL.appendingPathComponent("item")
            .appending(queryItems: [URLQueryItem(name: "id", value: String(itemID))])
        let pageResponse = try await http.send(HTTPRequest(
            url: itemURL,
            headers: authHeaders(for: session, referer: Self.baseURL.absoluteString)
        ))
        let html = pageResponse.utf8String
        guard let auth = HNPageParser.extractActionAuthToken(action: "hide", itemID: itemID, in: html) else {
            throw HNError.actionRejected("Hide action unavailable for item #\(itemID).")
        }

        var items = [
            URLQueryItem(name: "id", value: String(itemID)),
            URLQueryItem(name: "auth", value: auth),
        ]
        if !hidden {
            items.append(URLQueryItem(name: "un", value: "t"))
        }
        let hideURL = Self.baseURL.appendingPathComponent("hide").appending(queryItems: items)
        let response = try await http.send(HTTPRequest(
            url: hideURL,
            headers: authHeaders(for: session, referer: itemURL.absoluteString),
            followRedirects: false
        ))
        if let err = HNPageParser.detectError(inHTML: response.utf8String) {
            throw err
        }
        guard (200 ..< 400).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
    }

    public func flagItem(itemID: Int) async throws {
        let session = try requireSession()
        let itemURL = Self.baseURL.appendingPathComponent("item")
            .appending(queryItems: [URLQueryItem(name: "id", value: String(itemID))])
        let pageResponse = try await http.send(HTTPRequest(
            url: itemURL,
            headers: authHeaders(for: session, referer: Self.baseURL.absoluteString)
        ))
        let html = pageResponse.utf8String
        guard let auth = HNPageParser.extractActionAuthToken(action: "flag", itemID: itemID, in: html) else {
            throw HNError.actionRejected("Flag action unavailable for item #\(itemID).")
        }

        let flagURL = Self.baseURL.appendingPathComponent("flag").appending(queryItems: [
            URLQueryItem(name: "id", value: String(itemID)),
            URLQueryItem(name: "auth", value: auth),
        ])
        let response = try await http.send(HTTPRequest(
            url: flagURL,
            headers: authHeaders(for: session, referer: itemURL.absoluteString),
            followRedirects: false
        ))
        if let err = HNPageParser.detectError(inHTML: response.utf8String) {
            throw err
        }
        guard (200 ..< 400).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
    }

    // MARK: - Web-Only Feeds & User Lists

    /// Fetches story IDs from HN web-only feeds (`active`, `classic`, `pool`, `favorites?id=...`).
    public func fetchWebFeedStoryIDs(path: String, queryItems: [URLQueryItem] = []) async throws -> [Int] {
        var url = Self.baseURL.appendingPathComponent(path)
        if !queryItems.isEmpty {
            url = url.appending(queryItems: queryItems)
        }
        var headers: [String: String] = [:]
        if let session = currentSession() {
            headers["Cookie"] = session.cookieHeaderValue
        }
        let response = try await http.send(HTTPRequest(url: url, headers: headers))
        guard (200 ..< 300).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
        return HNPageParser.extractStoryIDs(fromFeedHTML: response.utf8String)
    }

    /// Fetches and parses the live Hacker News comment tree for a story directly from `item?id=...`.
    /// Omits the user `Cookie` header so public threads stay cache-friendly and do not burn per-account
    /// rate limits. Includes exact HN comment ranking and `[flagged]` / `[deleted]` nodes with nested
    /// replies.
    public func fetchWebThreadComments(
        itemID: Int,
        timeoutInterval: TimeInterval = 4.5,
        priority: Float? = 1.0
    ) async throws -> (comments: [HNItem], hasMorePages: Bool) {
        if let cooldownUntil = rateLimitCooldownUntil, Date() < cooldownUntil {
            throw HNError.rateLimited("Hacker News rate-limited recent requests. Using fast fallback.")
        }
        let url = Self.baseURL.appendingPathComponent("item")
            .appending(queryItems: [URLQueryItem(name: "id", value: String(itemID))])
        let response = try await http.send(HTTPRequest(
            url: url,
            timeoutInterval: timeoutInterval,
            priority: priority
        ))
        if response.statusCode == 429 || response.statusCode == 503 {
            rateLimitCooldownUntil = Date().addingTimeInterval(30)
            throw HNError.rateLimited("Hacker News rate-limited this request. Try again in a few seconds.")
        }
        guard (200 ..< 300).contains(response.statusCode) else {
            throw HNError.httpStatus(response.statusCode, nil)
        }
        let html = response.utf8String
        if html.utf8.count < 32768,
           case let .rateLimited(message) = HNPageParser.detectError(inHTML: html)
        {
            rateLimitCooldownUntil = Date().addingTimeInterval(30)
            throw HNError.rateLimited(message)
        }
        let parsed = HNPageParser.parseWebThreadComments(fromHTML: html, storyID: itemID)
        if parsed.comments.isEmpty,
           html.utf8.count >= 32768,
           case let .rateLimited(message) = HNPageParser.detectError(inHTML: html)
        {
            rateLimitCooldownUntil = Date().addingTimeInterval(30)
            throw HNError.rateLimited(message)
        }
        return parsed
    }

    // MARK: - Private Helpers

    private func requireSession() throws -> HNSession {
        guard let session = try sessionStore.loadSession() else {
            throw HNError.notAuthenticated
        }
        return session
    }

    private func authHeaders(for session: HNSession, referer: String) -> [String: String] {
        [
            "Cookie": session.cookieHeaderValue,
            "Referer": referer,
            "Origin": Self.baseURL.absoluteString,
        ]
    }
}
