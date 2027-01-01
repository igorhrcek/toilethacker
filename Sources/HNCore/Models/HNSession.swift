import Foundation
#if canImport(Security)
    import Security
#endif

/// Represents an authenticated Hacker News web session.
public struct HNSession: Codable, Sendable, Equatable {
    public let username: String
    /// Raw value of the `user` cookie issued by `news.ycombinator.com`.
    public let cookieValue: String
    public let signedInAt: Date

    public init(username: String, cookieValue: String, signedInAt: Date = Date()) {
        self.username = username
        self.cookieValue = cookieValue
        self.signedInAt = signedInAt
    }

    public var cookieHeaderValue: String {
        "user=\(cookieValue)"
    }
}

/// Persistence interface for the user's HN authentication session.
public protocol SessionStore: Sendable {
    func loadSession() throws -> HNSession?
    func saveSession(_ session: HNSession) throws
    func clearSession() throws
}

/// Thread-safe in-memory session store (great for tests and previews).
public final class InMemorySessionStore: SessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: HNSession?

    public init(initial: HNSession? = nil) {
        session = initial
    }

    public func loadSession() throws -> HNSession? {
        lock.lock()
        defer { lock.unlock() }
        return session
    }

    public func saveSession(_ session: HNSession) throws {
        lock.lock()
        defer { lock.unlock() }
        self.session = session
    }

    public func clearSession() throws {
        lock.lock()
        defer { lock.unlock() }
        session = nil
    }
}

#if canImport(Security)
    /// Production Keychain-backed session store for iOS and macOS.
    public final class KeychainSessionStore: SessionStore, Sendable {
        private let service: String
        private let account: String

        public init(service: String = "com.toilethacker.hn.session", account: String = "active-user") {
            self.service = service
            self.account = account
        }

        public func loadSession() throws -> HNSession? {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]

            var result: AnyObject?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound {
                return nil
            }
            guard status == errSecSuccess, let data = result as? Data else {
                throw HNError.storageFailure("Keychain read failed (\(status))")
            }
            return try JSONDecoder().decode(HNSession.self, from: data)
        }

        public func saveSession(_ session: HNSession) throws {
            let data = try JSONEncoder().encode(session)
            let baseQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
            ]

            SecItemDelete(baseQuery as CFDictionary)

            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

            let status = SecItemAdd(addQuery as CFDictionary, nil)
            guard status == errSecSuccess else {
                throw HNError.storageFailure("Keychain write failed (\(status))")
            }
        }

        public func clearSession() throws {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
            ]
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw HNError.storageFailure("Keychain delete failed (\(status))")
            }
        }
    }
#endif
