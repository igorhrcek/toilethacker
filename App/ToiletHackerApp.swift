import HNCore
import HNUI
import SwiftUI
import WidgetKit

@main
struct ToiletHackerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var env: AppEnvironment

    init() {
        // Tune shared URLCache for crisp favicon & lightweight asset caching.
        URLCache.shared = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 128 * 1024 * 1024
        )

        let store: SQLiteStore
        if let diskStore = try? SQLiteStore.defaultStore() {
            store = diskStore
        } else if let memoryStore = try? SQLiteStore(path: ":memory:") {
            store = memoryStore
        } else {
            preconditionFailure("Unable to initialize SQLiteStore")
        }

        let sessionStore: SessionStore
        #if canImport(Security)
            sessionStore = KeychainSessionStore()
        #else
            sessionStore = InMemorySessionStore()
        #endif

        let repository = HNRepository(
            http: URLSessionHTTPClient(),
            sessionStore: sessionStore,
            store: store
        )

        _env = State(initialValue: AppEnvironment(repository: repository))
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(env)
                .onOpenURL { url in
                    env.handleIncomingURL(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                }
        }
    }
}
