import HNCore
import SwiftUI

/// Root 5-tab Apollo-style shell hosting Feed, Search, Profile, Library, and Settings,
/// plus global sheets, live window tinting, and toasts.
public struct RootTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab = 0

    public init() {}

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var profileTabTitle: String {
        env.session?.username ?? "Profile"
    }

    public var body: some View {
        @Bindable var env = env

        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                FeedView()
                    .tabItem {
                        Label("Feed", systemImage: "newspaper")
                    }
                    .tag(0)

                SearchView()
                    .tabItem {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                    .tag(1)

                UserProfileView(username: nil, isSheet: false)
                    .tabItem {
                        Label(profileTabTitle, systemImage: "person.crop.circle")
                    }
                    .tag(2)

                SavedView()
                    .tabItem {
                        Label("Library", systemImage: "bookmark")
                    }
                    .tag(3)

                SettingsView()
                    .tabItem {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .tag(4)
            }
            .tint(palette.accent)
            .preferredColorScheme(env.settings.resolvedPreferredColorScheme)

            ToastOverlay(toast: env.toast, palette: palette)
                .padding(.bottom, 74)
                .allowsHitTesting(false)
        }
        .tint(palette.accent)
        .onAppear {
            PlatformWindowTint.apply(palette.accent)
        }
        .onChange(of: env.settings.accent) { _, _ in
            PlatformWindowTint.apply(palette.accent)
        }
        .onChange(of: env.settings.customAccentHex) { _, _ in
            PlatformWindowTint.apply(palette.accent)
        }
        .onChange(of: env.settings.appearanceMode) { _, _ in
            PlatformWindowTint.apply(palette.accent)
        }
        .onChange(of: env.settings.lightThemeID) { _, _ in
            PlatformWindowTint.apply(palette.accent)
        }
        .onChange(of: env.settings.darkThemeID) { _, _ in
            PlatformWindowTint.apply(palette.accent)
        }
        .onChange(of: env.settings.useThemeAccent) { _, _ in
            PlatformWindowTint.apply(palette.accent)
        }
        .onChange(of: systemColorScheme) { _, _ in
            PlatformWindowTint.apply(palette.accent)
        }
        .onChange(of: env.deepLinkedFeed) { _, feed in
            if feed != nil {
                selectedTab = 0
            }
        }
        .sheet(item: $env.presentedURL) { item in
            InAppBrowserView(
                url: item.url,
                entersReader: item.entersReader,
                barCollapsingEnabled: item.barCollapsingEnabled,
                accentColor: palette.accent
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $env.isPresentingAuth) {
            AuthSheetView(initialMode: env.authInitialMode)
        }
        .sheet(item: Binding(
            get: { env.presentedUsername.map(IdentifiableString.init) },
            set: { env.presentedUsername = $0?.value }
        )) { wrapped in
            UserProfileView(username: wrapped.value, isSheet: true)
        }
        .sheet(item: Binding(
            get: { env.deepLinkedStoryID.map(IdentifiableInt.init) },
            set: { env.deepLinkedStoryID = $0?.value }
        )) { wrapped in
            NavigationStack {
                ThreadView(itemID: wrapped.value)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { env.deepLinkedStoryID = nil }
                        }
                    }
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                env.recordAppActive()
            case .inactive, .background:
                env.flushUsageStats(syncToCloud: true)
            @unknown default:
                break
            }
        }
        .task {
            await env.bootstrap()
        }
    }
}

private struct IdentifiableString: Identifiable {
    let value: String
    var id: String { value }
}

private struct IdentifiableInt: Identifiable {
    let value: Int
    var id: Int { value }
}
