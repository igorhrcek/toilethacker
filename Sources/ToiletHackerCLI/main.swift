import Foundation
import HNCore
import HNUI

@main
struct ToiletHackerCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.contains("--live-smoke") {
            await runLiveSmokeTest()
        } else {
            print("ToiletHackerCLI — verifying HNCore + HNUI modules")
            let settings = AppSettings()
            let palette = ThemePalette.resolve(
                mode: settings.theme,
                accent: settings.accent,
                systemColorScheme: .light
            )
            print("Default feed: \(settings.defaultFeed.title), palette dark: \(palette.isDark)")
            print("Run with --live-smoke to benchmark live Hacker News feed + hybrid thread loading.")
        }
    }

    static func runLiveSmokeTest() async {
        do {
            let store = try SQLiteStore(path: ":memory:")
            let repo = HNRepository(sessionStore: InMemorySessionStore(), store: store)

            let t0 = Date()
            let (stories, _) = try await repo.loadFeed(.top, page: 0, pageSize: 15, forceRefresh: true)
            let feedMs = Int(Date().timeIntervalSince(t0) * 1000)
            print("Loaded \(stories.count) top stories in \(feedMs)ms")

            if let first = stories.first {
                let t1 = Date()
                let thread = try await repo.loadThread(itemID: first.id, forceRefresh: true)
                let threadMs = Int(Date().timeIntervalSince(t1) * 1000)
                let engine = CommentTreeEngine(story: thread)
                print(
                    "Loaded thread #\(thread.id) \"\(thread.cleanTitle)\" (\(engine.allRows.count) flattened comments) in \(threadMs)ms"
                )
            }
        } catch {
            fputs("Smoke test failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
