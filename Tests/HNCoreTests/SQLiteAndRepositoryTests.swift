import Foundation
import Testing
@testable import HNCore

@Suite("SQLiteStore & Hybrid HNRepository")
struct SQLiteAndRepositoryTests {
    @Test func sqlitePersistsFeedsThreadsBookmarksDraftsAndSettings() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let story = HNItem(
            id: 1001,
            kind: .story,
            author: "pg",
            title: "SQLite WAL Speed",
            score: 250,
            descendants: 88
        )

        // Feed snapshot
        try await store.saveFeedSnapshot([story], for: .top)
        let loadedFeed = await store.loadFeedSnapshot(for: .top)
        #expect(loadedFeed == [story])

        // Thread cache
        try await store.saveThread(story)
        let loadedThread = await store.loadThread(itemID: 1001)
        #expect(loadedThread?.item.id == 1001)

        // Read state & seen comment IDs
        try await store.markRead(story, seenCommentIDs: [10, 20, 30])
        #expect(await store.loadReadItemIDs().contains(1001))
        #expect(await store.loadSeenCommentIDs(for: 1001) == [10, 20, 30])

        // Bookmarks
        try await store.saveBookmark(story)
        #expect(await store.loadBookmarkIDs() == [1001])

        // Drafts
        let draft = SQLiteStore.Draft(key: "comment:1001", text: "Work in progress reply")
        try await store.saveDraft(draft)
        #expect(await store.loadDraft(key: "comment:1001")?.text == "Work in progress reply")

        // Settings
        var settings = AppSettings()
        settings.theme = .paper
        settings.blockAIPosts = true
        settings.mutedDomains = ["example.com"]
        try await store.saveSettings(settings)
        #expect(await store.loadSettings() == settings)

        // Export & import backup JSON
        let exported = try await store.exportBackupJSON()
        let parsed = try SQLiteStore.parseImportJSON(exported)
        #expect(parsed.settings == settings)
        #expect(parsed.itemIDs == [1001])

        // Also supports HACK-style plain array import
        let hackExport = Data("[40001, 40002, 40003]".utf8)
        let parsedHack = try SQLiteStore.parseImportJSON(hackExport)
        #expect(parsedHack.settings == nil)
        #expect(parsedHack.itemIDs == [40001, 40002, 40003])

        // Clearing transient cache preserves bookmarks and settings
        try await store.clearTransientCache()
        #expect(await store.loadFeedSnapshot(for: .top) == nil)
        #expect(await store.loadBookmarkIDs() == [1001])
        #expect(await store.loadSettings() == settings)
    }

    @Test func hybridRepositoryMergesAlgoliaTreeWithFirebaseOrderingAndFreshKids() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let mock = MockHTTPClient { req in
            let urlStr = req.url.absoluteString
            if urlStr.contains("hn.algolia.com/api/v1/items/500") {
                // Algolia has comments 10 and 20 in reverse order, and doesn't yet have brand-new 30.
                let json = """
                {
                  "id": 500,
                  "created_at_i": 1700000000,
                  "type": "story",
                  "author": "op",
                  "title": "Hybrid Speed Test",
                  "points": 120,
                  "children": [
                    {
                      "id": 20, "created_at_i": 1700000020, "type": "comment",
                      "author": "b", "text": "Second ranked", "parent_id": 500, "children": []
                    },
                    {
                      "id": 10, "created_at_i": 1700000010, "type": "comment",
                      "author": "a", "text": "First ranked", "parent_id": 500, "children": []
                    }
                  ]
                }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if urlStr.contains("firebaseio.com/v0/item/500.json") {
                let json = """
                {
                  "id": 500, "type": "story", "by": "op", "time": 1700000000,
                  "title": "Hybrid Speed Test", "score": 135, "descendants": 3, "kids": [10, 20, 30]
                }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            if urlStr.contains("firebaseio.com/v0/item/30.json") {
                let json = """
                { "id": 30, "type": "comment", "by": "c", "time": 1700000030, "text": "Brand new comment", "parent": 500 }
                """
                return HTTPResponse(statusCode: 200, data: Data(json.utf8))
            }
            return HTTPResponse(statusCode: 404)
        }

        let repo = HNRepository(http: mock, sessionStore: InMemorySessionStore(), store: store)
        let merged = try await repo.loadThread(itemID: 500, forceRefresh: true)

        #expect(merged.score == 135)
        #expect(merged.children.map(\.id) == [10, 20, 30])
        #expect(merged.children[2].text == "Brand new comment")
    }
}
