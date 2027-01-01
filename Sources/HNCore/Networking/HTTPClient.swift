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
    public var timeoutInterval: TimeInterval?
    public var priority: Float?

    public init(
        url: URL,
        method: Method = .get,
        headers: [String: String] = [:],
        body: Data? = nil,
        followRedirects: Bool = true,
        timeoutInterval: TimeInterval? = nil,
        priority: Float? = nil
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.followRedirects = followRedirects
        self.timeoutInterval = timeoutInterval
        self.priority = priority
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

    public init(timeoutInterval: TimeInterval = 12) {
        let baseConfig = URLSessionConfiguration.ephemeral
        baseConfig.httpShouldSetCookies = false
        baseConfig.httpCookieStorage = nil
        baseConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        baseConfig.waitsForConnectivity = false
        baseConfig.timeoutIntervalForRequest = min(timeoutInterval, 10)
        baseConfig.timeoutIntervalForResource = min(timeoutInterval * 2, 20)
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
        if let timeoutInterval = request.timeoutInterval {
            urlRequest.timeoutInterval = timeoutInterval
        }
        for (key, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }

        let session = request.followRedirects ? redirectingSession : noRedirectSession
        do {
            let (data, response): (Data, URLResponse)
            if let priority = request.priority {
                (data, response) = try await performDataTask(
                    session: session,
                    request: urlRequest,
                    priority: priority
                )
            } else {
                (data, response) = try await session.data(for: urlRequest)
            }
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

    private func performDataTask(
        session: URLSession,
        request: URLRequest,
        priority: Float
    ) async throws -> (Data, URLResponse) {
        let taskBox = DataTaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = session.dataTask(with: request) { data, response, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let data, let response {
                        continuation.resume(returning: (data, response))
                    } else {
                        continuation.resume(throwing: HNError.networkFailure("Empty network response"))
                    }
                }
                task.priority = priority
                let shouldCancel = taskBox.setTask(task)
                if shouldCancel {
                    task.cancel()
                } else {
                    task.resume()
                }
            }
        } onCancel: {
            taskBox.cancel()
        }
    }
}

private final class DataTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var isCancelled = false

    func setTask(_ newTask: URLSessionDataTask) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        task = newTask
        return isCancelled
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let current = task
        lock.unlock()
        current?.cancel()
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
