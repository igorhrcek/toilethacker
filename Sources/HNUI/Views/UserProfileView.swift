import HNCore
import SwiftUI

/// Dedicated Profile tab & sheet matching Hacker News's full profile capabilities:
/// centered header (avatar, username, points, join date, bio) + drill-down lists for
/// Submissions, Comment Threads, Favorite Stories/Comments, Upvoted Stories/Comments, and Hidden.
public struct UserProfileView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.dismiss) private var dismiss

    /// When `nil`, displays the currently signed-in account (or a clean Sign In / Sign Up landing).
    public let username: String?
    public let isSheet: Bool

    @State private var user: HNUser?
    @State private var isLoading = false
    @State private var errorMessage: String?

    public init(username: String? = nil, isSheet: Bool = false) {
        self.username = username
        self.isSheet = isSheet
    }

    private var activeUsername: String? {
        username ?? env.session?.username
    }

    private var isOwnProfile: Bool {
        guard let active = activeUsername, let signedIn = env.session?.username else {
            return false
        }
        return active.lowercased() == signedIn.lowercased()
    }

    private var showsLocalUsageStats: Bool {
        !isSheet && (username == nil || isOwnProfile)
    }

    private var availableSections: [HNRepository.UserActivityKind] {
        HNRepository.UserActivityKind.allCases.filter { kind in
            !kind.requiresOwnAccount || isOwnProfile
        }
    }

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var typography: ThemeTypography {
        ThemeTypography(settings: env.settings)
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let activeUsername {
                    profileContent(for: activeUsername)
                } else {
                    signedOutLanding
                }
            }
            .background(palette.background)
            .navigationTitle(
                isSheet ? (activeUsername ?? "Profile") :
                    (activeUsername == nil ? "Profile" : "")
            )
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if isSheet {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                } else if isOwnProfile {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button {
                                Task { await loadProfile() }
                            } label: {
                                Label("Refresh Profile", systemImage: "arrow.clockwise")
                            }
                            Divider()
                            Button(role: .destructive) {
                                Task { await env.signOut() }
                            } label: {
                                Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(palette.primaryText)
                        }
                    }
                }
            }
            .task(id: activeUsername) {
                await loadProfile()
            }
        }
        .tint(palette.accent)
    }

    private func profileContent(for targetUsername: String) -> some View {
        List {
            // Centered Apollo / HACK-inspired profile header
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(palette.accent.opacity(0.16))
                        .frame(width: 84, height: 84)
                    Circle()
                        .strokeBorder(palette.accent.opacity(0.35), lineWidth: 1.5)
                        .frame(width: 84, height: 84)
                    Text(String(targetUsername.prefix(1)).uppercased())
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.accent)
                }
                .padding(.top, 8)

                Text(targetUsername)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(palette.primaryText)

                if let karma = user?.karma ?? (isOwnProfile ? env.currentUser?.karma : nil) {
                    Text("\(karma.formatted()) points")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .monospacedDigit()
                } else if isLoading {
                    ProgressView()
                        .controlSize(.small)
                }

                if let created = user?
                    .joinedFormatted ?? (isOwnProfile ? env.currentUser?.joinedFormatted : nil)
                {
                    Text("Since \(created)")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.tertiaryText)
                }

                if let about = user?.about, !about.isEmpty {
                    RichTextView(
                        blocks: HNHTMLParser.parse(about),
                        palette: palette,
                        typography: typography,
                        onOpenURL: { env.openArticleURL($0) }
                    )
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(palette.surface)
                    )
                    .padding(.top, 6)
                }

                if let errorMessage, user == nil {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            if showsLocalUsageStats {
                Section {
                    NavigationLink {
                        UsageStatsView()
                    } label: {
                        UsageStatsSummaryCard(stats: env.usageStats, palette: palette)
                    }
                    .listRowBackground(palette.surface)
                } header: {
                    Text("Reading Stats")
                        .foregroundStyle(palette.secondaryText)
                }
            }

            // All Hacker News profile activity lists
            Section {
                ForEach(availableSections) { kind in
                    NavigationLink {
                        UserActivityListView(username: targetUsername, kind: kind)
                    } label: {
                        HStack(spacing: 13) {
                            Image(systemName: kind.systemImage)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .frame(width: 24)
                            Text(kind.title)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(palette.surface)
                }
            } header: {
                if showsLocalUsageStats {
                    Text("Hacker News")
                        .foregroundStyle(palette.secondaryText)
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .onAppear {
            if showsLocalUsageStats {
                env.flushUsageStats()
            }
        }
        .refreshable {
            await loadProfile()
        }
    }

    private var signedOutLanding: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(palette.accent.opacity(0.16))
                                .frame(width: 52, height: 52)
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 26, weight: .medium))
                                .foregroundStyle(palette.accent)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Hacker News Account")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(palette.primaryText)
                            Text("Sign in to upvote, reply, and view your karma and submissions.")
                                .font(.system(size: 13))
                                .foregroundStyle(palette.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 10) {
                        Button {
                            env.presentAuth(mode: .signIn)
                        } label: {
                            Text("Sign In")
                                .font(.system(size: 14.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .foregroundStyle(.white)
                                .background(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(palette.accent)
                                )
                        }
                        .buttonStyle(TactileButtonStyle())

                        Button {
                            env.presentAuth(mode: .signUp)
                        } label: {
                            Text("Create Account")
                                .font(.system(size: 14.5, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .foregroundStyle(palette.primaryText)
                                .background(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(palette.elevatedSurface)
                                )
                        }
                        .buttonStyle(TactileButtonStyle())
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(palette.surface)
            }

            if showsLocalUsageStats {
                Section {
                    NavigationLink {
                        UsageStatsView()
                    } label: {
                        UsageStatsSummaryCard(
                            stats: env.usageStats,
                            palette: palette,
                            showsQuickPills: false
                        )
                    }
                    .listRowBackground(palette.surface)

                    UsageStatsQuickTeaserGrid(stats: env.usageStats, palette: palette)
                        .padding(.vertical, 4)
                        .listRowBackground(palette.surface)
                } header: {
                    Text("Your Reading Stats")
                        .foregroundStyle(palette.secondaryText)
                } footer: {
                    Text("Tracked locally on device - no Hacker News account required.")
                        .foregroundStyle(palette.tertiaryText)
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .onAppear {
            if showsLocalUsageStats {
                env.flushUsageStats()
            }
        }
    }

    private func loadProfile() async {
        guard let target = activeUsername else {
            user = nil
            return
        }
        isLoading = true
        errorMessage = nil
        do {
            let loaded = try await env.repository.fetchUser(username: target)
            user = loaded
            if isOwnProfile {
                env.currentUser = loaded
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

/// Drill-down screen for any of the 7 Hacker News user activity lists.
private struct UserActivityListView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    let username: String
    let kind: HNRepository.UserActivityKind

    @State private var items: [HNItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var selectedThread: HNItem?

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var typography: ThemeTypography {
        ThemeTypography(settings: env.settings)
    }

    var body: some View {
        Group {
            if isLoading, items.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    ProgressView("Loading \(kind.title)…")
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if let errorMessage, items.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Text(errorMessage)
                        .foregroundStyle(palette.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Button("Try Again") {
                        Task { await loadItems() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if items.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: kind.systemImage)
                        .font(.system(size: 30))
                        .foregroundStyle(palette.tertiaryText)
                    Text("No \(kind.title.lowercased()) yet")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List {
                    ForEach(items) { item in
                        VStack(spacing: 0) {
                            if item.kind == .comment {
                                commentRow(item)
                            } else {
                                StoryRowView(
                                    item: item,
                                    isRead: env.settings.trackVisitedStories && env.readIDs.contains(item.id),
                                    isUpvoted: env.upvotedIDs.contains(item.id),
                                    isBookmarked: env.bookmarkedIDs.contains(item.id),
                                    siteIconStyle: env.settings.siteIconStyle,
                                    siteIconColorMode: env.settings.siteIconColorMode,
                                    layoutStyle: env.settings.storyLayoutStyle,
                                    cleanPrefixes: env.settings.cleanStoryPrefixes,
                                    tintMetadataAccent: env.settings.tintMetadataAccent,
                                    palette: palette,
                                    typography: typography,
                                    onTapStory: {
                                        env.markRead(item)
                                        if let url = item.url, env.settings.rowTapBehavior == .openArticle {
                                            env.openArticleURL(url)
                                        } else {
                                            selectedThread = item
                                        }
                                    },
                                    onTapComments: {
                                        env.markRead(item)
                                        selectedThread = item
                                    }
                                )
                            }
                            Rectangle()
                                .fill(palette.separator)
                                .frame(height: 0.5)
                                .padding(.leading, 16)
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(palette.background)
                    }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 1)
                .scrollContentBackground(.hidden)
                .refreshable {
                    await loadItems()
                }
            }
        }
        .background(palette.background)
        .navigationTitle(kind.title)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .navigationDestination(item: $selectedThread) { item in
                ThreadView(itemID: item.storyID ?? item.parentID ?? item.id)
            }
            .task {
                await loadItems()
            }
    }

    private func commentRow(_ item: HNItem) -> some View {
        Button {
            selectedThread = item
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if let author = item.author {
                        HStack(spacing: 3) {
                            Image(systemName: "person")
                                .font(.system(size: 10, weight: .medium))
                            Text(author)
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(palette.primaryText)
                    }
                    HStack(spacing: 3) {
                        Image(systemName: "clock")
                            .font(.system(size: 10, weight: .medium))
                        Text(item.relativeAge())
                            .monospacedDigit()
                    }
                    .foregroundStyle(palette.tertiaryText)
                    Spacer()
                }
                .font(typography.metadata)

                Text(HNHTMLParser.plainText(from: item.text ?? ""))
                    .font(typography.commentBody)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(5)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }

    private func loadItems() async {
        isLoading = true
        errorMessage = nil
        do {
            items = try await env.repository.fetchUserActivity(username: username, kind: kind)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
