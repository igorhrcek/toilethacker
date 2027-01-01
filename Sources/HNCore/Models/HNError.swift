import Foundation

/// Typed errors across networking, authentication, parsing, and persistence.
public enum HNError: Error, LocalizedError, Sendable, Equatable {
    case invalidURL(String)
    case networkFailure(String)
    case httpStatus(Int, String?)
    case decodingFailure(String)
    case notAuthenticated
    case invalidCredentials
    case usernameTaken
    case invalidAccountInput(String)
    case rateLimited(String)
    case expiredToken
    case actionRejected(String)
    case itemNotFound(Int)
    case storageFailure(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidURL(url):
            "Invalid URL: \(url)"
        case let .networkFailure(message):
            "Network error: \(message)"
        case let .httpStatus(code, detail):
            if let detail, !detail.isEmpty {
                "Server returned HTTP \(code): \(detail)"
            } else {
                "Server returned HTTP \(code)"
            }
        case let .decodingFailure(detail):
            "Failed to decode response: \(detail)"
        case .notAuthenticated:
            "Sign in with your Hacker News account to do that."
        case .invalidCredentials:
            "Incorrect username or password."
        case .usernameTaken:
            "That username is already taken on Hacker News."
        case let .invalidAccountInput(reason):
            reason
        case let .rateLimited(message):
            message
        case .expiredToken:
            "Your session token expired. Please refresh and try again."
        case let .actionRejected(reason):
            reason
        case let .itemNotFound(id):
            "Item #\(id) could not be found."
        case let .storageFailure(detail):
            "Local storage error: \(detail)"
        }
    }
}
