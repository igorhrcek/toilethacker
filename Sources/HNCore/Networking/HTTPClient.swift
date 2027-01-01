import Foundation

/// Lightweight HTTP request abstraction for clean dependency injection and unit testing.
public struct HTTPRequest: Sendable {
    public enum Method: String, Sendable {
        case get = "GET"
        case post = "POST"
    }

    public let url: URL
    public let method: Method
    public var headers: [String: String]
    public var body: Data?
    public var followRedirects: Bool

    public init(
        url: URL,
        method: Method = .get,
        headers: [String: String] = [:],
        body: Data? = nil,
        followRedirects: Bool = true
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.followRedirects = followRedirects
    }

    /// Creates an `application/x-www-form-urlencoded` POST request.
    public static func formPost(
        url: URL,
        fields: [(String, String)],
        headers: [String: String] = [:],
        followRedirects: Bool = false
    ) -> HTTPRequest {
        var allHeaders = headers
        allHeaders["Content-Type"] = "application/x-www-form-urlencoded; charset=utf-8"

        let encodedBody = fields.map { key, value in
            "\(formEncode(key))=\(formEncode(value))"
        }.joined(separator: "&")

        return HTTPRequest(
            url: url,
            method: .post,
            headers: allHeaders,
            body: encodedBody.data(using: .utf8),
            followRedirects: followRedirects
        )
    }

    public static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._* ")
        return value
            .addingPercentEncoding(withAllowedCharacters: allowed)?
            .replacingOccurrences(of: " ", with: "+") ?? value
    }
}

/// Lightweight HTTP response abstraction.
public struct HTTPResponse: Sendable {
    public let statusCode: Int
    public let headers: [String: String]
    public let data: Data
    public let url: URL?

    public init(statusCode: Int, headers: [String: String] = [:], data: Data = Data(), url: URL? = nil) {
        self.statusCode = statusCode
        self.headers = headers
        self.data = data
        self.url = url
    }

    public var utf8String: String {
        String(decoding: data, as: UTF8.self)
    }

    public func header(named name: String) -> String? {
        let lower = name.lowercased()
        return headers.first(where: { $0.key.lowercased() == lower })?.value
    }
}

public protocol HTTPClientProtocol: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

/// High-performance `URLSession`-backed HTTP client with explicit cookie control and optional redirect
/// capture.
public final class URLSessionHTTPClient: HTTPClientProtocol, @unchecked Sendable {
    private let redirectingSession: URLSession
    private let noRedirectSession: URLSession
    private let noRedirectDelegate: NoRedirectDelegate

    public init(timeoutInterval: TimeInterval = 15) {
        let baseConfig = URLSessionConfiguration.ephemeral
        baseConfig.httpShouldSetCookies = false
        baseConfig.httpCookieStorage = nil
        baseConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        baseConfig.timeoutIntervalForRequest = timeoutInterval
        baseConfig.timeoutIntervalForResource = timeoutInterval * 2
        baseConfig.httpMaximumConnectionsPerHost = 16
        baseConfig.httpAdditionalHeaders = [
            "User-Agent": "ToiletHacker/1.0 (iOS; High-Performance HN Client)",
            "Accept-Encoding": "gzip, deflate, br",
        ]

        redirectingSession = URLSession(configuration: baseConfig)

        let noRedirectConfig = (baseConfig.copy() as? URLSessionConfiguration) ?? baseConfig
        let delegate = NoRedirectDelegate()
        noRedirectDelegate = delegate
        noRedirectSession = URLSession(
            configuration: noRedirectConfig,
            delegate: delegate,
            delegateQueue: nil
        )
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.httpBody = request.body
        for (key, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }

        let session = request.followRedirects ? redirectingSession : noRedirectSession
        do {
            let (data, response) = try await session.data(for: urlRequest)
            guard let http = response as? HTTPURLResponse else {
                throw HNError.networkFailure("Unexpected non-HTTP response")
            }
            var headers: [String: String] = [:]
            for (k, v) in http.allHeaderFields {
                if let ks = k as? String, let vs = v as? String {
                    headers[ks] = vs
                }
            }
            return HTTPResponse(
                statusCode: http.statusCode,
                headers: headers,
                data: data,
                url: http.url
            )
        } catch let error as HNError {
            throw error
        } catch {
            throw HNError.networkFailure(error.localizedDescription)
        }
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
