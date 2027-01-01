import Foundation
import Testing
@testable import HNCore

@Suite("CommentTreeEngine, ContentFilterEngine & Utilities")
struct CommentTreeAndFilterTests {
    private func sampleStory() -> HNItem {
        let grandchild = HNItem(
            id: 30,
            kind: .comment,
            author: "op_user",
            text: "Thanks for the feedback!",
            parentID: 20
        )
        let childA = HNItem(
            id: 20,
            kind: .comment,
            author: "bob",
            text: "Great write-up on Swift.",
            parentID: 10,
            children: [grandchild]
        )
        let root1 = HNItem(
            id: 10,
            kind: .comment,
            author: "alice",
            text: "First root comment",
            parentID: 1,
            children: [childA]
        )
        let root2 = HNItem(
            id: 40,
            kind: .comment,
            author: "carol",
            text: "Second root comment mentioning Swift",
            parentID: 1
        )
        return HNItem(
            id: 1,
            kind: .story,
            author: "op_user",
            title: "Building a Fast HN Client",
            descendants: 4,
            children: [root1, root2]
        )
    }

    @Test func flattensTreeComputesOPNewAndCollapse() {
        var engine = CommentTreeEngine(story: sampleStory(), previouslySeenIDs: [10, 20])
        #expect(engine.allRows.count == 4)
        #expect(engine.allRows.map(\.id) == [10, 20, 30, 40])
        #expect(engine.allRows.map(\.depth) == [0, 1, 2, 0])
        #expect(engine.allRows[0].descendantCount == 2)
        #expect(engine.allRows[2].isOP == true)
        #expect(engine.allRows[0].isNewSinceLastVisit == false)
        #expect(engine.allRows[2].isNewSinceLastVisit == true)
        #expect(engine.newCommentCount == 2)

        // Collapse root 10 -> hides 20 and 30, keeps 10 and 40 visible
        engine.toggleCollapse(10)
        #expect(engine.visibleRows.map(\.id) == [10, 40])

        // Expanding ancestors of 30 uncollapses 10
        engine.expandAncestors(of: 30)
        #expect(engine.visibleRows.map(\.id) == [10, 20, 30, 40])

        // Collapse to Top from grandchild 30 collapses root 10 and returns 10
        let collapsedRoot = engine.collapseToTop(for: 30)
        #expect(collapsedRoot == 10)
        #expect(engine.visibleRows.map(\.id) == [10, 40])
    }

    @Test func rootNavigationAncestorsAndInThreadSearch() {
        let engine = CommentTreeEngine(story: sampleStory())
        #expect(engine.nextRootID(after: 10) == 40)
        #expect(engine.nextRootID(after: 40) == nil)
        #expect(engine.previousRootID(before: 30) == 10)
        #expect(engine.previousRootID(before: 40) == 10)

        let ancestors = engine.ancestors(of: 30)
        #expect(ancestors.map(\.id) == [10, 20])

        let matches = engine.searchMatches(query: "swift")
        #expect(matches == [20, 40])
    }

    @Test func aiFilterAvoidsFalsePositives() {
        // Should block AI posts
        #expect(ContentFilterEngine.matchesAI("OpenAI releases GPT-5") == true)
        #expect(ContentFilterEngine.matchesAI("Why AI agents are taking over") == true)
        #expect(ContentFilterEngine.matchesAI("Running local LLMs on M4") == true)
        #expect(ContentFilterEngine.matchesAI("Show HN: Vibe coding an OS") == true)

        // Must NOT false-positive on normal English words containing "ai"
        #expect(ContentFilterEngine.matchesAI("Air quality sensors across Europe") == false)
        #expect(ContentFilterEngine.matchesAI("Daily Mail redesigns web stack") == false)
        #expect(ContentFilterEngine.matchesAI("Wait-free queues in Rust") == false)
        #expect(ContentFilterEngine.matchesAI("Fair scheduling in Linux 7.0") == false)
    }

    @Test func contentFilterAppliesAllRulesAndReportsReasons() {
        var settings = AppSettings()
        settings.blockAIPosts = true
        settings.hideReadPosts = true
        settings.mutedDomains = ["medium.com"]
        settings.mutedUsers = ["spammer"]
        settings.mutedKeywords = ["blockchain"]

        let items = [
            HNItem(
                id: 1,
                author: "pg",
                title: "Clean PostgreSQL Indexing Guide",
                url: URL(string: "https://postgresql.org/docs")
            ),
            HNItem(
                id: 2,
                author: "dev",
                title: "New Claude benchmark results",
                url: URL(string: "https://example.com/1")
            ),
            HNItem(
                id: 3,
                author: "dev",
                title: "A Medium essay",
                url: URL(string: "https://engineering.medium.com/post")
            ),
            HNItem(
                id: 4,
                author: "spammer",
                title: "Normal title",
                url: URL(string: "https://example.com/2")
            ),
            HNItem(
                id: 5,
                author: "dev",
                title: "Already read story",
                url: URL(string: "https://example.com/3")
            ),
            HNItem(
                id: 6,
                author: "dev",
                title: "Distributed blockchain ledger",
                url: URL(string: "https://example.com/4")
            ),
        ]

        let result = ContentFilterEngine.filter(items: items, settings: settings, readIDs: [5], hiddenIDs: [])
        #expect(result.visible.map(\.id) == [1])
        #expect(result.blocked.count == 5)
    }

    @Test func urlSanitizerDeepLinksAndSearchSyntax() throws {
        let dirty =
            try #require(URL(string: "https://example.com/post?id=42&utm_source=twitter&fbclid=xyz&ref=hn"))
        let clean = HNURLUtilities.sanitized(dirty)
        #expect(clean.absoluteString == "https://example.com/post?id=42")

        #expect(try HNURLUtilities
            .extractItemID(
                from: #require(URL(string: "https://news.ycombinator.com/item?id=51147543"))
            ) ==
            51_147_543)
        #expect(try HNURLUtilities
            .extractItemID(from: #require(URL(string: "toilethacker://item/98765"))) == 98765)

        let query = HNSearchQuery(rawText: "sqlite #comment @date by:pg points>150").resolved()
        #expect(query.rawText == "sqlite")
        #expect(query.kind == .comment)
        #expect(query.sort == .date)
        #expect(query.author == "pg")
        #expect(query.minPoints == 150)

        let pollQuery = HNSearchQuery(rawText: "languages #poll @dang points>=50").resolved()
        #expect(pollQuery.rawText == "languages")
        #expect(pollQuery.kind == .poll)
        #expect(pollQuery.author == "dang")
        #expect(pollQuery.minPoints == 50)

        let combinedQuery = HNSearchQuery(rawText: "swift #story #comment").resolved()
        #expect(combinedQuery.rawText == "swift")
        #expect(combinedQuery.kind == .all)
    }
}
