import Foundation
import HNCore
import HNUI

@main
struct ToiletHackerCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.contains("--bench-threads") {
            await runThreadBenchmark()
        } else if args.contains("--live-smoke") {
            await runLiveSmokeTest()
        } else {
            print("ToiletHackerCLI - verifying HNCore + HNUI modules")
            let settings = AppSettings()
            let palette = ThemePalette.resolve(
                mode: settings.theme,
                accent: settings.accent,
                systemColorScheme: .light
            )
            print("Default feed: \(settings.defaultFeed.title), palette dark: \(palette.isDark)")
            print("Run with --live-smoke or --bench-threads to benchmark live Hacker News loading.")
        }
    }

    static func runThreadBenchmark() async {
        do {
            let store = try SQLiteStore(path: ":memory:")
            let repo = HNRepository(sessionStore: InMemorySessionStore(), store: store)

            let feedStart = Date()
            let (stories, _) = try await repo.loadFeed(.top, page: 0, pageSize: 30, forceRefresh: true)
            let feedMs = Int(Date().timeIntervalSince(feedStart) * 1000)
            print("Warmed top feed (\(stories.count) stories) in \(feedMs)ms")

            let small = Array(stories.filter { (2 ... 18).contains($0.descendants) }.prefix(2))
            let medium = Array(stories.filter { (25 ... 100).contains($0.descendants) }.prefix(2))
            let large = Array(stories.filter { $0.descendants >= 150 }.prefix(1))
            let sample = small + medium + large

            for story in sample {
                let start = Date()
                var firstPaintMs: Int?
                var finalTree: HNItem?
                var emissions = 0
                for try await update in repo.loadThreadStream(
                    itemID: story.id,
                    knownStory: story,
                    forceRefresh: true
                ) {
                    emissions += 1
                    if firstPaintMs == nil, !update.children.isEmpty || update.descendants == 0 {
                        firstPaintMs = Int(Date().timeIntervalSince(start) * 1000)
                    }
                    finalTree = update
                }
                let totalMs = Int(Date().timeIntervalSince(start) * 1000)

                let parseStart = Date()
                let engine = finalTree.map { CommentTreeEngine(story: $0) }
                let parseMs = Int(Date().timeIntervalSince(parseStart) * 1000)

                let warmStart = Date()
                var warmCount = 0
                for try await _ in repo.loadThreadStream(
                    itemID: story.id,
                    knownStory: story,
                    forceRefresh: false
                ) {
                    warmCount += 1
                }
                let warmMs = Int(Date().timeIntervalSince(warmStart) * 1000)

                let rowCount = engine?.allRows.count ?? 0
                print(
                    "[\(story.descendants) desc | \(rowCount) rows] #\(story.id): "
                        + "first=\(firstPaintMs ?? totalMs)ms total=\(totalMs)ms "
                        + "parse=\(parseMs)ms warm=\(warmMs)ms emissions=\(emissions) warmHits=\(warmCount)"
                )
            }
        } catch {
            fputs("Benchmark failed: \(error.localizedDescription)\n", stderr)
            exit(1)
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
