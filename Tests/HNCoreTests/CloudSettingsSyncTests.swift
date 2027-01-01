import Foundation
import Testing
@testable import HNCore

final class MockCloudKeyValueBacking: CloudKeyValueBacking, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data] = [:]
    private(set) var synchronizeCalls = 0
    var synchronizeResult = true

    func data(forKey key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    func set(_ data: Data?, forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = data
    }

    @discardableResult
    func synchronize() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        synchronizeCalls += 1
        return synchronizeResult
    }
}

struct CloudSettingsSyncTests {
    @Test func pushAndPullRoundTrip() throws {
        let backing = MockCloudKeyValueBacking()
        let sync = CloudSettingsSync(backing: backing)

        var settings = AppSettings()
        settings.theme = .oledBlack
        settings.font = .mono
        settings.accent = .emerald
        let timestamp = Date(timeIntervalSince1970: 1_750_000_000)

        let pushed = sync.push(settings, updatedAt: timestamp)
        #expect(pushed == true)

        let pulled = try #require(sync.pull())
        #expect(pulled.version == 1)
        #expect(pulled.updatedAt == timestamp)
        #expect(pulled.settings == settings)
    }

    @Test func resolveFreshInstallRestoresCloudSettings() {
        var cloudSettings = AppSettings()
        cloudSettings.theme = .dark
        let cloudPayload = CloudSettingsPayload(
            updatedAt: Date(timeIntervalSince1970: 1_750_000_100),
            settings: cloudSettings
        )

        let resolution = CloudSettingsSync.resolve(local: nil, cloud: cloudPayload)
        #expect(resolution == .applyCloud(cloudPayload))
    }

    @Test func resolveLocalOnlyPushesToCloud() {
        var localSettings = AppSettings()
        localSettings.font = .serif
        let localDate = Date(timeIntervalSince1970: 1_750_000_200)

        let resolution = CloudSettingsSync.resolve(local: (localSettings, localDate), cloud: nil)
        #expect(resolution == .pushLocal(localSettings, updatedAt: localDate))
    }

    @Test func resolveBothEmptyIsUpToDate() {
        let resolution = CloudSettingsSync.resolve(local: nil, cloud: nil)
        #expect(resolution == .upToDate(lastSyncedAt: nil))
    }

    @Test func resolveNewerCloudWins() {
        var localSettings = AppSettings()
        localSettings.theme = .light
        var cloudSettings = AppSettings()
        cloudSettings.theme = .oledBlack

        let cloudPayload = CloudSettingsPayload(
            updatedAt: Date(timeIntervalSince1970: 2000),
            settings: cloudSettings
        )

        let resolution = CloudSettingsSync.resolve(
            local: (localSettings, Date(timeIntervalSince1970: 1000)),
            cloud: cloudPayload
        )
        #expect(resolution == .applyCloud(cloudPayload))
    }

    @Test func resolveNewerLocalWins() {
        var localSettings = AppSettings()
        localSettings.accent = .indigo
        var cloudSettings = AppSettings()
        cloudSettings.accent = .hnOrange

        let localDate = Date(timeIntervalSince1970: 3000)
        let cloudPayload = CloudSettingsPayload(
            updatedAt: Date(timeIntervalSince1970: 2000),
            settings: cloudSettings
        )

        let resolution = CloudSettingsSync.resolve(
            local: (localSettings, localDate),
            cloud: cloudPayload
        )
        #expect(resolution == .pushLocal(localSettings, updatedAt: localDate))
    }

    @Test func resolveIdenticalSettingsIsUpToDate() {
        var settings = AppSettings()
        settings.hideReadPosts = true
        let older = Date(timeIntervalSince1970: 1000)
        let newer = Date(timeIntervalSince1970: 5000)

        let resolution = CloudSettingsSync.resolve(
            local: (settings, older),
            cloud: CloudSettingsPayload(updatedAt: newer, settings: settings)
        )
        #expect(resolution == .upToDate(lastSyncedAt: newer))
    }

    @Test func sqliteSavedSettingsRecordTracksFreshInstallAndTimestamp() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let initial = await store.loadSavedSettingsRecord()
        #expect(initial == nil)

        var settings = AppSettings()
        settings.syncSettingsToiCloud = false
        settings.rowPaddingPoints = 18
        let savedAt = Date(timeIntervalSince1970: 1_760_000_000.25)

        try await store.saveSettings(settings, updatedAt: savedAt)

        let record = try #require(await store.loadSavedSettingsRecord())
        #expect(record.settings == settings)
        #expect(abs(record.updatedAt.timeIntervalSince1970 - savedAt.timeIntervalSince1970) < 0.001)
    }

    @Test func pullReturnsNilOnCorruptCloudData() {
        let backing = MockCloudKeyValueBacking()
        backing.set(Data("not json".utf8), forKey: CloudSettingsSync.storageKey)
        let sync = CloudSettingsSync(backing: backing)
        #expect(sync.pull() == nil)
    }
}
