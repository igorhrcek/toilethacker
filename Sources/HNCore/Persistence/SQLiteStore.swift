import Foundation
import SQLite3

/// High-performance WAL-mode SQLite3 persistence layer (zero external dependencies).
/// Powers 0ms cold-start feed snapshots, offline thread cache, read tracking, bookmarks,
/// auto-saved drafts, search history, and settings storage.
public actor SQLiteStore {
    public struct Draft: Codable, Sendable, Equatable, Identifiable {
        public let key: String
        public var title: String
        public var url: String
        public var text: String
        public var updatedAt: Date

        public var id: String { key }

        public init(
            key: String,
            title: String = "",
            url: String = "",
            text: String = "",
            updatedAt: Date = Date()
        ) {
            self.key = key
            self.title = title
            self.url = url
            self.text = text
            self.updatedAt = updatedAt
        }
    }

    public struct SavedEntry: Codable, Sendable, Equatable, Identifiable {
        public let item: HNItem
        public let savedAt: Date

        public var id: Int { item.id }
    }

    public struct ReadHistoryEntry: Codable, Sendable, Equatable, Identifiable {
        public let item: HNItem
        public let readAt: Date

        public var id: Int { item.id }
    }

    private final class SQLiteHandle: @unchecked Sendable {
        let pointer: OpaquePointer
        init(_ pointer: OpaquePointer) {
            self.pointer = pointer
        }

        deinit {
            sqlite3_close(pointer)
        }
    }

    private let dbPath: String
    private let handle: SQLiteHandle
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(path: String) throws {
        dbPath = path
        if path != ":memory:" {
            let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var rawHandle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &rawHandle, flags, nil) == SQLITE_OK, let rawHandle else {
            let msg = rawHandle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open SQLite"
            if let rawHandle { sqlite3_close(rawHandle) }
            throw HNError.storageFailure(msg)
        }
        handle = SQLiteHandle(rawHandle)
        try Self.configureAndMigrate(rawHandle)
    }

    /// Creates a default on-disk store inside the app's Application Support directory.
    public static func defaultStore() throws -> SQLiteStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let path = base.appendingPathComponent("ToiletHacker/store.sqlite").path
        return try SQLiteStore(path: path)
    }

    // MARK: - Schema

    private static func configureAndMigrate(_ db: OpaquePointer) throws {
        let sql = """
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        PRAGMA temp_store = MEMORY;
        PRAGMA foreign_keys = ON;

        CREATE TABLE IF NOT EXISTS feed_snapshots (
            feed TEXT PRIMARY KEY,
            payload BLOB NOT NULL,
            updated_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS thread_cache (
            item_id INTEGER PRIMARY KEY,
            payload BLOB NOT NULL,
            updated_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS read_items (
            item_id INTEGER PRIMARY KEY,
            payload BLOB,
            seen_comment_ids BLOB,
            read_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS saved_items (
            item_id INTEGER PRIMARY KEY,
            payload BLOB NOT NULL,
            saved_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS item_flags (
            item_id INTEGER NOT NULL,
            flag TEXT NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (item_id, flag)
        );

        CREATE TABLE IF NOT EXISTS drafts (
            draft_key TEXT PRIMARY KEY,
            payload BLOB NOT NULL,
            updated_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS search_history (
            query TEXT PRIMARY KEY,
            searched_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS app_kv (
            key TEXT PRIMARY KEY,
            value BLOB NOT NULL
        );
        """
        try execRaw(db, sql: sql)
    }

    // MARK: - Feed Snapshots

    public func saveFeedSnapshot(_ items: [HNItem], for feed: HNFeed) throws {
        let data = try encoder.encode(items)
        try executeStatement(
            "INSERT OR REPLACE INTO feed_snapshots (feed, payload, updated_at) VALUES (?, ?, ?);"
        ) { stmt in
            bindText(stmt, index: 1, value: feed.rawValue)
            bindBlob(stmt, index: 2, data: data)
            sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        }
    }

    public func loadFeedSnapshot(for feed: HNFeed) -> [HNItem]? {
        var result: [HNItem]?
        _ = try? queryStatement(
            "SELECT payload FROM feed_snapshots WHERE feed = ?;"
        ) { stmt in
            bindText(stmt, index: 1, value: feed.rawValue)
        } onRow: { stmt in
            if let data = readBlob(stmt, column: 0) {
                result = try? decoder.decode([HNItem].self, from: data)
            }
        }
        return result
    }

    // MARK: - Thread Cache

    public func saveThread(_ item: HNItem) throws {
        let data = try encoder.encode(item)
        try executeStatement(
            "INSERT OR REPLACE INTO thread_cache (item_id, payload, updated_at) VALUES (?, ?, ?);"
        ) { stmt in
            sqlite3_bind_int64(stmt, 1, Int64(item.id))
            bindBlob(stmt, index: 2, data: data)
            sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        }
    }

    public func loadThread(itemID: Int) -> (item: HNItem, updatedAt: Date)? {
        var result: (HNItem, Date)?
        _ = try? queryStatement(
            "SELECT payload, updated_at FROM thread_cache WHERE item_id = ?;"
        ) { stmt in
            sqlite3_bind_int64(stmt, 1, Int64(itemID))
        } onRow: { stmt in
            if let data = readBlob(stmt, column: 0),
               let item = try? decoder.decode(HNItem.self, from: data)
            {
                let date = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1))
                result = (item, date)
            }
        }
        return result
    }

    // MARK: - Read History & Seen Comments

    public func markRead(_ item: HNItem, seenCommentIDs: Set<Int>? = nil) throws {
        let itemData = try encoder.encode(item.withoutChildren)
        let seenData = try seenCommentIDs.map { try encoder.encode(Array($0)) }
        try executeStatement(
            """
            INSERT INTO read_items (item_id, payload, seen_comment_ids, read_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(item_id) DO UPDATE SET
                payload = COALESCE(excluded.payload, read_items.payload),
                seen_comment_ids = COALESCE(excluded.seen_comment_ids, read_items.seen_comment_ids),
                read_at = excluded.read_at;
            """
        ) { stmt in
            sqlite3_bind_int64(stmt, 1, Int64(item.id))
            bindBlob(stmt, index: 2, data: itemData)
            if let seenData {
                bindBlob(stmt, index: 3, data: seenData)
            } else {
                sqlite3_bind_null(stmt, 3)
            }
            sqlite3_bind_double(stmt, 4, Date().timeIntervalSince1970)
        }
    }

    public func loadReadItemIDs() -> Set<Int> {
        var ids: Set<Int> = []
        _ = try? queryStatement("SELECT item_id FROM read_items;") { _ in } onRow: { stmt in
            ids.insert(Int(sqlite3_column_int64(stmt, 0)))
        }
        return ids
    }

    public func loadSeenCommentIDs(for storyID: Int) -> Set<Int>? {
        var seen: Set<Int>?
        _ = try? queryStatement("SELECT seen_comment_ids FROM read_items WHERE item_id = ?;") { stmt in
            sqlite3_bind_int64(stmt, 1, Int64(storyID))
        } onRow: { stmt in
            if let data = readBlob(stmt, column: 0),
               let arr = try? decoder.decode([Int].self, from: data)
            {
                seen = Set(arr)
            }
        }
        return seen
    }

    public func loadReadHistory(limit: Int = 100) -> [ReadHistoryEntry] {
        var entries: [ReadHistoryEntry] = []
        var toCompact: [HNItem] = []
        _ = try? queryStatement(
            "SELECT payload, read_at FROM read_items WHERE payload IS NOT NULL ORDER BY read_at DESC LIMIT ?;"
        ) { stmt in
            sqlite3_bind_int64(stmt, 1, Int64(limit))
        } onRow: { stmt in
            if let data = readBlob(stmt, column: 0),
               let item = try? decoder.decode(HNItem.self, from: data)
            {
                let compact = item.withoutChildren
                if !item.children.isEmpty {
                    toCompact.append(compact)
                }
                let date = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1))
                entries.append(ReadHistoryEntry(item: compact, readAt: date))
            }
        }
        for compact in toCompact {
            if let data = try? encoder.encode(compact) {
                try? executeStatement("UPDATE read_items SET payload = ? WHERE item_id = ?;") { stmt in
                    bindBlob(stmt, index: 1, data: data)
                    sqlite3_bind_int64(stmt, 2, Int64(compact.id))
                }
            }
        }
        return entries
    }

    public func clearReadHistory() throws {
        try execRaw(requireDB(), sql: "DELETE FROM read_items;")
    }

    // MARK: - Bookmarks (Saved Items)

    public func saveBookmark(_ item: HNItem) throws {
        let data = try encoder.encode(item.withoutChildren)
        try executeStatement(
            "INSERT OR REPLACE INTO saved_items (item_id, payload, saved_at) VALUES (?, ?, ?);"
        ) { stmt in
            sqlite3_bind_int64(stmt, 1, Int64(item.id))
            bindBlob(stmt, index: 2, data: data)
            sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        }
    }

    public func removeBookmark(itemID: Int) throws {
        try executeStatement("DELETE FROM saved_items WHERE item_id = ?;") { stmt in
            sqlite3_bind_int64(stmt, 1, Int64(itemID))
        }
    }

    public func loadBookmarks() -> [SavedEntry] {
        var entries: [SavedEntry] = []
        var toCompact: [HNItem] = []
        _ = try? queryStatement(
            "SELECT payload, saved_at FROM saved_items ORDER BY saved_at DESC;"
        ) { _ in } onRow: { stmt in
            if let data = readBlob(stmt, column: 0),
               let item = try? decoder.decode(HNItem.self, from: data)
            {
                let compact = item.withoutChildren
                if !item.children.isEmpty {
                    toCompact.append(compact)
                }
                let date = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1))
                entries.append(SavedEntry(item: compact, savedAt: date))
            }
        }
        for compact in toCompact {
            if let data = try? encoder.encode(compact) {
                try? executeStatement("UPDATE saved_items SET payload = ? WHERE item_id = ?;") { stmt in
                    bindBlob(stmt, index: 1, data: data)
                    sqlite3_bind_int64(stmt, 2, Int64(compact.id))
                }
            }
        }
        return entries
    }

    public func loadBookmarkIDs() -> Set<Int> {
        var ids: Set<Int> = []
        _ = try? queryStatement("SELECT item_id FROM saved_items;") { _ in } onRow: { stmt in
            ids.insert(Int(sqlite3_column_int64(stmt, 0)))
        }
        return ids
    }

    // MARK: - Item Flags (Upvoted / Hidden)

    public func setItemFlag(_ flag: String, itemID: Int, enabled: Bool) throws {
        if enabled {
            try executeStatement(
                "INSERT OR REPLACE INTO item_flags (item_id, flag, updated_at) VALUES (?, ?, ?);"
            ) { stmt in
                sqlite3_bind_int64(stmt, 1, Int64(itemID))
                bindText(stmt, index: 2, value: flag)
                sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
            }
        } else {
            try executeStatement("DELETE FROM item_flags WHERE item_id = ? AND flag = ?;") { stmt in
                sqlite3_bind_int64(stmt, 1, Int64(itemID))
                bindText(stmt, index: 2, value: flag)
            }
        }
    }

    public func loadItemIDs(withFlag flag: String) -> Set<Int> {
        var ids: Set<Int> = []
        _ = try? queryStatement("SELECT item_id FROM item_flags WHERE flag = ?;") { stmt in
            bindText(stmt, index: 1, value: flag)
        } onRow: { stmt in
            ids.insert(Int(sqlite3_column_int64(stmt, 0)))
        }
        return ids
    }

    // MARK: - Drafts

    public func saveDraft(_ draft: Draft) throws {
        let data = try encoder.encode(draft)
        try executeStatement(
            "INSERT OR REPLACE INTO drafts (draft_key, payload, updated_at) VALUES (?, ?, ?);"
        ) { stmt in
            bindText(stmt, index: 1, value: draft.key)
            bindBlob(stmt, index: 2, data: data)
            sqlite3_bind_double(stmt, 3, draft.updatedAt.timeIntervalSince1970)
        }
    }

    public func loadDraft(key: String) -> Draft? {
        var found: Draft?
        _ = try? queryStatement("SELECT payload FROM drafts WHERE draft_key = ?;") { stmt in
            bindText(stmt, index: 1, value: key)
        } onRow: { stmt in
            if let data = readBlob(stmt, column: 0) {
                found = try? decoder.decode(Draft.self, from: data)
            }
        }
        return found
    }

    public func loadAllDrafts() -> [Draft] {
        var list: [Draft] = []
        _ = try? queryStatement("SELECT payload FROM drafts ORDER BY updated_at DESC;") { _ in
        } onRow: { stmt in
            if let data = readBlob(stmt, column: 0),
               let draft = try? decoder.decode(Draft.self, from: data)
            {
                list.append(draft)
            }
        }
        return list
    }

    public func deleteDraft(key: String) throws {
        try executeStatement("DELETE FROM drafts WHERE draft_key = ?;") { stmt in
            bindText(stmt, index: 1, value: key)
        }
    }

    // MARK: - Search History

    public func recordSearchQuery(_ query: String) throws {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try executeStatement(
            "INSERT OR REPLACE INTO search_history (query, searched_at) VALUES (?, ?);"
        ) { stmt in
            bindText(stmt, index: 1, value: trimmed)
            sqlite3_bind_double(stmt, 2, Date().timeIntervalSince1970)
        }
    }

    public func loadSearchHistory(limit: Int = 15) -> [String] {
        var queries: [String] = []
        _ = try? queryStatement(
            "SELECT query FROM search_history ORDER BY searched_at DESC LIMIT ?;"
        ) { stmt in
            sqlite3_bind_int64(stmt, 1, Int64(limit))
        } onRow: { stmt in
            if let cStr = sqlite3_column_text(stmt, 0) {
                queries.append(String(cString: cStr))
            }
        }
        return queries
    }

    public func clearSearchHistory() throws {
        try execRaw(requireDB(), sql: "DELETE FROM search_history;")
    }

    // MARK: - Settings & Backup

    public func saveSettings(_ settings: AppSettings, updatedAt: Date = Date()) throws {
        let data = try encoder.encode(settings)
        let timestampData = Data(String(updatedAt.timeIntervalSince1970).utf8)
        try executeStatement("INSERT OR REPLACE INTO app_kv (key, value) VALUES ('settings', ?);") { stmt in
            bindBlob(stmt, index: 1, data: data)
        }
        try executeStatement(
            "INSERT OR REPLACE INTO app_kv (key, value) VALUES ('settings_updated_at', ?);"
        ) { stmt in
            bindBlob(stmt, index: 1, data: timestampData)
        }
    }

    /// Loads saved settings and their last-updated timestamp, or `nil` on a fresh install.
    public func loadSavedSettingsRecord() -> (settings: AppSettings, updatedAt: Date)? {
        var decodedSettings: AppSettings?
        _ = try? queryStatement("SELECT value FROM app_kv WHERE key = 'settings';") { _ in } onRow: { stmt in
            if let data = readBlob(stmt, column: 0),
               let decoded = try? decoder.decode(AppSettings.self, from: data)
            {
                decodedSettings = decoded
            }
        }
        guard let decodedSettings else { return nil }

        var timestamp: Date = .distantPast
        _ = try? queryStatement(
            "SELECT value FROM app_kv WHERE key = 'settings_updated_at';"
        ) { _ in } onRow: { stmt in
            if let data = readBlob(stmt, column: 0),
               let raw = String(data: data, encoding: .utf8),
               let seconds = TimeInterval(raw)
            {
                timestamp = Date(timeIntervalSince1970: seconds)
            }
        }
        return (decodedSettings, timestamp)
    }

    public func loadSettings() -> AppSettings {
        loadSavedSettingsRecord()?.settings ?? AppSettings()
    }

    // MARK: - Usage Stats

    public func saveUsageStats(_ stats: UsageStats, updatedAt: Date = Date()) throws {
        let data = try encoder.encode(stats)
        let timestampData = Data(String(updatedAt.timeIntervalSince1970).utf8)
        try executeStatement("INSERT OR REPLACE INTO app_kv (key, value) VALUES ('usage_stats', ?);") { stmt in
            bindBlob(stmt, index: 1, data: data)
        }
        try executeStatement(
            "INSERT OR REPLACE INTO app_kv (key, value) VALUES ('usage_stats_updated_at', ?);"
        ) { stmt in
            bindBlob(stmt, index: 1, data: timestampData)
        }
    }

    /// Loads saved usage stats and their last-updated timestamp, or `nil` if never persisted.
    public func loadSavedUsageStatsRecord() -> (stats: UsageStats, updatedAt: Date)? {
        var decodedStats: UsageStats?
        _ = try? queryStatement("SELECT value FROM app_kv WHERE key = 'usage_stats';") { _ in
        } onRow: { stmt in
            if let data = readBlob(stmt, column: 0),
               let decoded = try? decoder.decode(UsageStats.self, from: data)
            {
                decodedStats = decoded
            }
        }
        guard let decodedStats else { return nil }

        var timestamp: Date = .distantPast
        _ = try? queryStatement(
            "SELECT value FROM app_kv WHERE key = 'usage_stats_updated_at';"
        ) { _ in } onRow: { stmt in
            if let data = readBlob(stmt, column: 0),
               let raw = String(data: data, encoding: .utf8),
               let seconds = TimeInterval(raw)
            {
                timestamp = Date(timeIntervalSince1970: seconds)
            }
        }
        return (decodedStats, timestamp)
    }

    public func loadUsageStats() -> UsageStats {
        loadSavedUsageStatsRecord()?.stats ?? UsageStats()
    }

    /// Exports settings, saved bookmark IDs, and usage stats as formatted JSON.
    public func exportBackupJSON() throws -> Data {
        let settings = loadSettings()
        let savedIDs = loadBookmarks().map(\.item.id)
        let stats = loadUsageStats()
        let bundle = ToiletHackerBackup(settings: settings, savedItemIDs: savedIDs, usageStats: stats)
        let pretty = JSONEncoder()
        pretty.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try pretty.encode(bundle)
    }

    public struct ImportedBackup: Sendable, Equatable {
        public let settings: AppSettings?
        public let itemIDs: [Int]
        public let usageStats: UsageStats?

        public init(settings: AppSettings?, itemIDs: [Int], usageStats: UsageStats?) {
            self.settings = settings
            self.itemIDs = itemIDs
            self.usageStats = usageStats
        }
    }

    /// Parses either a `ToiletHackerBackup` JSON file or a raw `[Int]` array of Hacker News item IDs.
    public nonisolated static func parseImportBundle(_ data: Data) throws -> ImportedBackup {
        let decoder = JSONDecoder()
        if let bundle = try? decoder.decode(ToiletHackerBackup.self, from: data) {
            return ImportedBackup(
                settings: bundle.settings,
                itemIDs: bundle.savedItemIDs,
                usageStats: bundle.usageStats
            )
        }
        if let ids = try? decoder.decode([Int].self, from: data) {
            return ImportedBackup(settings: nil, itemIDs: ids, usageStats: nil)
        }
        if let strings = try? decoder.decode([String].self, from: data) {
            let ids = strings.compactMap(Int.init)
            if !ids.isEmpty {
                return ImportedBackup(settings: nil, itemIDs: ids, usageStats: nil)
            }
        }
        throw HNError
            .decodingFailure("Expected a Toilet Hacker backup JSON or an array of Hacker News item IDs.")
    }

    /// Parses either a `ToiletHackerBackup` JSON file or a raw `[Int]` array of Hacker News item IDs.
    public nonisolated static func parseImportJSON(_ data: Data) throws
        -> (settings: AppSettings?, itemIDs: [Int])
    {
        let parsed = try parseImportBundle(data)
        return (parsed.settings, parsed.itemIDs)
    }

    // MARK: - Cache Maintenance

    /// Clears transient caches (feeds & threads) while preserving bookmarks, drafts, read state, and
    /// settings.
    public func clearTransientCache() throws {
        try execRaw(requireDB(), sql: "DELETE FROM feed_snapshots; DELETE FROM thread_cache; VACUUM;")
    }

    /// Approximate on-disk size in bytes (including WAL).
    public func approximateDiskUsageBytes() -> Int64 {
        guard dbPath != ":memory:" else { return 0 }
        let fm = FileManager.default
        let paths = [dbPath, "\(dbPath)-wal", "\(dbPath)-shm"]
        return paths.reduce(Int64(0)) { acc, path in
            let size = (try? fm.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
            return acc + size
        }
    }

    // MARK: - SQLite Low-Level Helpers

    private func requireDB() throws -> OpaquePointer {
        handle.pointer
    }

    private static func execRaw(_ db: OpaquePointer, sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errorMessage)
        if rc != SQLITE_OK {
            let msg = errorMessage.map { String(cString: $0) } ?? "SQLite error \(rc)"
            if let errorMessage { sqlite3_free(errorMessage) }
            throw HNError.storageFailure(msg)
        }
    }

    private func execRaw(_ db: OpaquePointer, sql: String) throws {
        try Self.execRaw(db, sql: sql)
    }

    private func executeStatement(_ sql: String, bind: (OpaquePointer) -> Void) throws {
        let db = try requireDB()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HNError.storageFailure(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt)
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            throw HNError.storageFailure(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func queryStatement(
        _ sql: String,
        bind: (OpaquePointer) -> Void,
        onRow: (OpaquePointer) -> Void
    ) throws {
        let db = try requireDB()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HNError.storageFailure(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt)
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                onRow(stmt)
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw HNError.storageFailure(String(cString: sqlite3_errmsg(db)))
            }
        }
    }

    private func bindText(_ stmt: OpaquePointer, index: Int32, value: String) {
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, index, value, -1, transient)
    }

    private func bindBlob(_ stmt: OpaquePointer, index: Int32, data: Data) {
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        data.withUnsafeBytes { rawBuffer in
            _ = sqlite3_bind_blob(stmt, index, rawBuffer.baseAddress, Int32(data.count), transient)
        }
    }

    private func readBlob(_ stmt: OpaquePointer, column: Int32) -> Data? {
        guard let bytes = sqlite3_column_blob(stmt, column) else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, column))
        return Data(bytes: bytes, count: count)
    }
}
