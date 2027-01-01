import Foundation

/// Versioned payload stored in iCloud Key-Value Storage for cross-device settings sync.
public struct CloudSettingsPayload: Codable, Sendable, Equatable {
    public let version: Int
    public let updatedAt: Date
    public let settings: AppSettings

    public init(version: Int = 1, updatedAt: Date = Date(), settings: AppSettings) {
        self.version = version
        self.updatedAt = updatedAt
        self.settings = settings
    }
}

/// Abstract key-value store backing for cloud settings synchronization.
public protocol CloudKeyValueBacking: Sendable {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    @discardableResult func synchronize() -> Bool
}

/// Production backing that resolves `NSUbiquitousKeyValueStore.default` dynamically per call.
public struct UbiquitousCloudKeyValueBacking: CloudKeyValueBacking, Sendable {
    public init() {}

    public func data(forKey key: String) -> Data? {
        #if canImport(Darwin)
            NSUbiquitousKeyValueStore.default.data(forKey: key)
        #else
            nil
        #endif
    }

    public func set(_ data: Data?, forKey key: String) {
        #if canImport(Darwin)
            NSUbiquitousKeyValueStore.default.set(data, forKey: key)
        #endif
    }

    @discardableResult
    public func synchronize() -> Bool {
        #if canImport(Darwin)
            NSUbiquitousKeyValueStore.default.synchronize()
        #else
            false
        #endif
    }
}

/// Coordinates automatic iCloud Key-Value Store backup and restore for `AppSettings`.
public struct CloudSettingsSync: Sendable {
    public static let storageKey = "com.toilethacker.settings.v1"

    public let backing: any CloudKeyValueBacking

    public init(backing: any CloudKeyValueBacking = UbiquitousCloudKeyValueBacking()) {
        self.backing = backing
    }

    public func pull() -> CloudSettingsPayload? {
        backing.synchronize()
        guard let data = backing.data(forKey: Self.storageKey) else { return nil }
        return try? JSONDecoder().decode(CloudSettingsPayload.self, from: data)
    }

    @discardableResult
    public func push(_ settings: AppSettings, updatedAt: Date = Date()) -> Bool {
        let payload = CloudSettingsPayload(updatedAt: updatedAt, settings: settings)
        guard let data = try? JSONEncoder().encode(payload) else { return false }
        backing.set(data, forKey: Self.storageKey)
        return backing.synchronize()
    }

    public enum SyncResolution: Equatable, Sendable {
        case applyCloud(CloudSettingsPayload)
        case pushLocal(AppSettings, updatedAt: Date)
        case upToDate(lastSyncedAt: Date?)
    }

    /// Resolves local vs. cloud settings using last-write-wins timestamp comparison.
    /// Fresh installs (`local == nil`) always restore from iCloud when cloud settings exist.
    public static func resolve(
        local: (settings: AppSettings, updatedAt: Date)?,
        cloud: CloudSettingsPayload?
    ) -> SyncResolution {
        switch (local, cloud) {
        case (nil, let cloudPayload?):
            return .applyCloud(cloudPayload)
        case (nil, nil):
            return .upToDate(lastSyncedAt: nil)
        case (let localRecord?, nil):
            return .pushLocal(localRecord.settings, updatedAt: localRecord.updatedAt)
        case let (localRecord?, cloudPayload?):
            if localRecord.settings == cloudPayload.settings {
                return .upToDate(lastSyncedAt: max(localRecord.updatedAt, cloudPayload.updatedAt))
            }
            if cloudPayload.updatedAt > localRecord.updatedAt {
                return .applyCloud(cloudPayload)
            }
            return .pushLocal(localRecord.settings, updatedAt: localRecord.updatedAt)
        }
    }
}

/// Versioned payload stored in iCloud Key-Value Storage for cross-device usage stats sync.
public struct CloudUsageStatsPayload: Codable, Sendable, Equatable {
    public let version: Int
    public let updatedAt: Date
    public let stats: UsageStats

    public init(version: Int = 1, updatedAt: Date = Date(), stats: UsageStats) {
        self.version = version
        self.updatedAt = updatedAt
        self.stats = stats
    }
}

/// Coordinates automatic iCloud Key-Value Store backup and CRDT merge for `UsageStats`.
public struct CloudUsageStatsSync: Sendable {
    public static let storageKey = "com.toilethacker.usage_stats.v1"

    public let backing: any CloudKeyValueBacking

    public init(backing: any CloudKeyValueBacking = UbiquitousCloudKeyValueBacking()) {
        self.backing = backing
    }

    public func pull() -> CloudUsageStatsPayload? {
        backing.synchronize()
        guard let data = backing.data(forKey: Self.storageKey) else { return nil }
        return try? JSONDecoder().decode(CloudUsageStatsPayload.self, from: data)
    }

    @discardableResult
    public func push(_ stats: UsageStats, updatedAt: Date = Date()) -> Bool {
        let payload = CloudUsageStatsPayload(updatedAt: updatedAt, stats: stats)
        guard let data = try? JSONEncoder().encode(payload) else { return false }
        backing.set(data, forKey: Self.storageKey)
        return backing.synchronize()
    }

    public enum StatsSyncResolution: Equatable, Sendable {
        case applyMerged(UsageStats, shouldPushToCloud: Bool)
        case pushLocal(UsageStats)
        case upToDate
    }

    /// Resolves local vs. cloud usage stats via monotonic CRDT merge (respecting resets).
    public static func resolve(
        local: UsageStats?,
        cloud: UsageStats?
    ) -> StatsSyncResolution {
        switch (local, cloud) {
        case (nil, nil):
            return .upToDate
        case (nil, let cloudStats?):
            return .applyMerged(cloudStats, shouldPushToCloud: false)
        case (let localStats?, nil):
            return .pushLocal(localStats)
        case let (localStats?, cloudStats?):
            if localStats == cloudStats {
                return .upToDate
            }
            let merged = UsageStats.merged(localStats, cloudStats)
            if merged == localStats {
                return .pushLocal(localStats)
            }
            return .applyMerged(merged, shouldPushToCloud: merged != cloudStats)
        }
    }
}
