import Foundation
import Testing
@testable import HNCore
@testable import HNUI

private final class StubHTTP: HTTPClientProtocol, @unchecked Sendable {
    let handler: @Sendable (HTTPRequest) throws -> HTTPResponse
    init(_ handler: @escaping @Sendable (HTTPRequest) throws -> HTTPResponse) {
        self.handler = handler
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        try handler(request)
    }
}

@Suite("HNUI ViewModels & Theme")
@MainActor
struct ViewModelTests {
    @Test func themePaletteResolvesAllModes() {
        for mode in AppSettings.ThemeMode.allCases {
            for accent in AppSettings.AccentPalette.allCases {
                let light = ThemePalette.resolve(mode: mode, accent: accent, systemColorScheme: .light)
                let dark = ThemePalette.resolve(mode: mode, accent: accent, systemColorScheme: .dark)
                if mode == .light || mode == .paper {
                    #expect(light.isDark == false)
                    #expect(dark.isDark == false)
                } else if mode == .dark || mode == .oledBlack {
                    #expect(light.isDark == true)
                    #expect(dark.isDark == true)
                } else {
                    #expect(light.isDark == false)
                    #expect(dark.isDark == true)
                }
            }
        }
    }

    @Test func optimisticUpvoteRollsBackWhenServerRejects() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let session = HNSession(username: "alice", cookieValue: "alice&tok")
        let mock = StubHTTP { _ in
            HTTPResponse(statusCode: 200, data: Data("Can't make that vote.".utf8))
        }
        let repo = HNRepository(
            http: mock,
            sessionStore: InMemorySessionStore(initial: session),
            store: store
        )
        let env = AppEnvironment(repository: repo)
        await env.bootstrap()

        let story = HNItem(id: 9001, title: "Test Story", score: 10)
        await env.toggleUpvote(for: story)

        // Failed request should roll back cleanly
        #expect(!env.upvotedIDs.contains(9001))
        #expect(env.toast?.style == .error)
    }

    @Test func authViewModelValidatesSignUpPasswords() {
        let vm = AuthViewModel(mode: .signUp)
        vm.username = "igor"
        vm.password = "12345"
        vm.confirmPassword = "12345"
        #expect(vm.canSubmit == false)
        #expect(vm.validationHint?.contains("8 characters") == true)

        vm.password = "password123"
        vm.confirmPassword = "different"
        #expect(vm.canSubmit == false)
        #expect(vm.validationHint == "Passwords do not match.")

        vm.confirmPassword = "password123"
        #expect(vm.canSubmit == true)
        #expect(vm.validationHint == nil)
    }

    @Test func threadViewModelStepsSearchMatchesAndExpandsAncestors() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let grandchild = HNItem(
            id: 30,
            kind: .comment,
            author: "alice",
            text: "Needle hidden deep",
            parentID: 20
        )
        let child = HNItem(
            id: 20,
            kind: .comment,
            author: "bob",
            text: "Middle reply",
            parentID: 10,
            children: [grandchild]
        )
        let root = HNItem(
            id: 10,
            kind: .comment,
            author: "carol",
            text: "Root comment",
            parentID: 1,
            children: [child]
        )
        let story = HNItem(
            id: 1,
            kind: .story,
            author: "op",
            title: "Story",
            descendants: 3,
            children: [root]
        )
        try await store.saveThread(story)

        let mock = StubHTTP { _ in HTTPResponse(statusCode: 404) }
        let repo = HNRepository(http: mock, sessionStore: InMemorySessionStore(), store: store)
        let env = AppEnvironment(repository: repo)

        let vm = ThreadViewModel(story: story)
        await vm.load(using: env, forceRefresh: false)

        vm.toggleCollapse(10, haptics: false)
        #expect(vm.visibleRows.map(\.id) == [10])

        vm.searchQuery = "needle"
        #expect(vm.searchMatchIDs == [30])

        let jumpedID = vm.stepSearchMatch(delta: 0)
        #expect(jumpedID == 30)
        // Ancestors automatically expanded so match 30 is visible!
        #expect(vm.visibleRows.map(\.id) == [10, 20, 30])
    }

    @Test func settingsDecodesLegacyJSONAndResolvesCustomAccent() throws {
        let legacyJSON = Data(#"{"theme":"oledBlack","blockAIPosts":true}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        #expect(decoded.theme == .oledBlack)
        #expect(decoded.blockAIPosts == true)
        #expect(decoded.siteIconStyle == .small)
        #expect(decoded.threadRailStyle == .multiColor)
        #expect(decoded.collapseBehavior == .tap)

        var custom = decoded
        custom.accent = .custom
        custom.customAccentHex = 0x12AB34
        custom.mutedTextContrast = true
        let palette = ThemePalette.resolve(settings: custom, systemColorScheme: .dark)
        #expect(palette.isDark == true)
        #expect(palette.depthGuideColor(for: 2, style: .off) == .clear)
    }

    @Test func hideAndUnhideUpdateBlockedFilterAndSQLitePersistence() async throws {
        let store = try SQLiteStore(path: ":memory:")
        let mock = StubHTTP { _ in HTTPResponse(statusCode: 404) }
        let repo = HNRepository(http: mock, sessionStore: InMemorySessionStore(), store: store)
        let env = AppEnvironment(repository: repo)
        let story = HNItem(id: 51146, title: "TRELLIS.3", score: 120)

        let vm = FeedViewModel()
        vm.rawItems = [story]

        env.hideItem(story)
        let afterHide = vm.filtered(using: env)
        #expect(afterHide.visible.isEmpty)
        #expect(afterHide.blocked.count == 1)
        #expect(afterHide.blocked[0].item.id == 51146)
        #expect(afterHide.blocked[0].reason == "Hidden")

        env.unhideItem(story.id)
        let afterUnhide = vm.filtered(using: env)
        #expect(afterUnhide.blocked.isEmpty)
        #expect(afterUnhide.visible.map(\.id) == [51146])
        #expect(env.toast?.text == "Story restored")

        // Allow async SQLite flag write to flush and verify persistence
        try await Task.sleep(for: .milliseconds(50))
        let persistedHidden = await store.loadItemIDs(withFlag: "hidden")
        #expect(!persistedHidden.contains(51146))
    }
}
