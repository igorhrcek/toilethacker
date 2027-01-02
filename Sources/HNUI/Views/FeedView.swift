import HNCore
import SwiftUI

/// Primary Hacker News feed screen backed by native 120fps `List` cell recycling,
/// instant 0ms cached launch, native swipe actions, mindful pagination, and filtered-post inspection.
public struct FeedView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var viewModel = FeedViewModel()
    @State private var selectedStoryForThread: HNItem?
    @State private var isShowingCompose = false
    @State private var isShowingBlockedSheet = false
    @State private var hasLoadedOnce = false

    public init() {}

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var typography: ThemeTypography {
        ThemeTypography(settings: env.settings)
    }

    public var body: some View {
        let filterResult = viewModel.filtered(using: env)

        NavigationStack {
            ZStack {
                palette.background.ignoresSafeArea()

                if viewModel.isLoading && filterResult.visible.isEmpty {
                    loadingState
                } else if let error = viewModel.errorMessage, filterResult.visible.isEmpty {
                    errorState(error)
                } else {
                    storyList(filterResult: filterResult)
                }
            }
            .navigationTitle("")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        feedPickerMenu
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            if env.session == nil {
                                env.presentAuth(mode: .signIn)
                                env.showToast(
                                    "Sign in to submit a post",
                                    systemImage: "person.crop.circle",
                                    style: .info
                                )
                            } else {
                                isShowingCompose = true
                            }
                        } label: {
                            Image(systemName: "square.and.pencil")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                        }
                        .accessibilityLabel("Submit story")
                    }
                }
                .navigationDestination(item: $selectedStoryForThread) { story in
                    ThreadView(story: story)
                }
                .sheet(isPresented: $isShowingCompose) {
                    ComposePostView {
                        Task { await viewModel.refresh(using: env, forceRefresh: true) }
                    }
                }
                .sheet(isPresented: $isShowingBlockedSheet) {
                    BlockedPostsSheet(viewModel: viewModel) { item in
                        isShowingBlockedSheet = false
                        selectedStoryForThread = item
                    }
                }
                .task {
                    guard !hasLoadedOnce else { return }
                    hasLoadedOnce = true
                    if let pending = env.deepLinkedFeed {
                        env.deepLinkedFeed = nil
                        await viewModel.switchFeed(to: pending, using: env)
                    } else {
                        await viewModel.loadInitial(using: env)
                    }
                }
                .onChange(of: env.deepLinkedFeed) { _, newFeed in
                    guard let newFeed else { return }
                    env.deepLinkedFeed = nil
                    Task { await viewModel.switchFeed(to: newFeed, using: env) }
                }
                .onChange(of: env.deepLinkedStoryID) { _, newID in
                    guard newID == nil else { return }
                    Task { await viewModel.runDeferredRefreshIfNeeded(using: env) }
                }
                .onChange(of: env.settings.storyLayoutStyle) { _, _ in
                    viewModel.preloadVisibleWindow(using: env)
                }
        }
    }

    private var feedPickerMenu: some View {
        Menu {
            Section("Feeds") {
                ForEach(HNFeed.primaryFeeds) { feed in
                    Button {
                        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
                        Task { await viewModel.switchFeed(to: feed, using: env) }
                    } label: {
                        Label(
                            feed.title,
                            systemImage: feed == viewModel.selectedFeed ? "checkmark" : feed.systemImage
                        )
                    }
                }
            }
            Menu("More Feeds") {
                ForEach(HNFeed.extendedFeeds) { feed in
                    Button {
                        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
                        Task { await viewModel.switchFeed(to: feed, using: env) }
                    } label: {
                        Label(
                            feed.title,
                            systemImage: feed == viewModel.selectedFeed ? "checkmark" : feed.systemImage
                        )
                    }
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: viewModel.selectedFeed.systemImage)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Text(viewModel.selectedFeed.title)
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 16)
            .frame(minWidth: 112, minHeight: 38)
            .background(Capsule().fill(palette.surface))
            .overlay {
                Capsule()
                    .strokeBorder(palette.separator, lineWidth: 0.75)
            }
            .frame(minHeight: 44)
            .contentShape(Capsule())
        }
        .accessibilityLabel("Select feed: \(viewModel.selectedFeed.title)")
        .accessibilityIdentifier("feed-picker-menu")
    }

    private func storyList(filterResult: FilterResult) -> some View {
        List {
            if !filterResult.blocked.isEmpty {
                Button {
                    isShowingBlockedSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.accent)
                        Text("\(filterResult.blocked.count) filtered by your rules")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                        Spacer()
                        Text("Review")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(palette.surface)
                }
                .buttonStyle(.borderless)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(palette.surface)
            }

            ForEach(Array(filterResult.visible.enumerated()), id: \.element.id) { index, item in
                VStack(spacing: 0) {
                    StoryRowView(
                        item: item,
                        rank: index + 1,
                        isRead: env.settings.trackVisitedStories && env.readIDs.contains(item.id),
                        isUpvoted: env.upvotedIDs.contains(item.id),
                        isBookmarked: env.bookmarkedIDs.contains(item.id),
                        siteIconStyle: env.settings.siteIconStyle,
                        siteIconColorMode: env.settings.siteIconColorMode,
                        layoutStyle: env.settings.storyLayoutStyle,
                        showRankNumber: env.settings.showRankNumbers,
                        cleanPrefixes: env.settings.cleanStoryPrefixes,
                        tintMetadataAccent: env.settings.tintMetadataAccent,
                        palette: palette,
                        typography: typography,
                        onTapStory: { handlePrimaryTap(on: item) },
                        onTapComments: { openThread(for: item) }
                    )
                    Rectangle()
                        .fill(palette.separator)
                        .frame(height: 0.5)
                        .padding(.leading, 16)
                }
                .background(palette.background)
                .nativeApolloSwipe(
                    leadingShort: swipeAction(for: env.settings.storyLeadingSwipe, item: item),
                    trailingShort: swipeAction(for: env.settings.storyTrailingSwipe, item: item),
                    hapticsEnabled: env.settings.hapticsEnabled
                )
                .contextMenu {
                    storyContextMenu(for: item)
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(palette.background)
                .onAppear {
                    viewModel.noteItemAppeared(at: index, in: filterResult.visible, using: env)
                    if !env.settings.disableInfiniteScroll,
                       index >= filterResult.visible.count - 5
                    {
                        Task { await viewModel.loadMore(using: env) }
                    }
                }
            }

            if viewModel.hasMore, !filterResult.visible.isEmpty {
                paginationFooter
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(palette.background)
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 1)
        .scrollContentBackground(.hidden)
        .scrollIndicators(env.settings.hideScrollIndicators ? .hidden : .visible)
        .background(palette.background)
        .trackScrollDistance { delta in
            env.addScrollDistance(points: delta)
        }
        .refreshable {
            env.recordFeedRefresh()
            await viewModel.refresh(using: env, forceRefresh: true)
        }
    }

    private var paginationFooter: some View {
        HStack {
            Spacer()
            if viewModel.isLoadingMore {
                ProgressView()
                    .padding(.vertical, 20)
            } else if env.settings.disableInfiniteScroll {
                Button {
                    Task { await viewModel.loadMore(using: env) }
                } label: {
                    Text("Load More Stories")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(palette.surface))
                }
                .buttonStyle(.borderless)
                .padding(.vertical, 18)
            } else {
                Color.clear.frame(height: 12)
            }
            Spacer()
        }
    }

    private var loadingState: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Loading \(viewModel.selectedFeed.title)…")
                .font(.system(size: 14))
                .foregroundStyle(palette.secondaryText)
        }
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 30))
                .foregroundStyle(palette.secondaryText)
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("Try Again") {
                Task { await viewModel.refresh(using: env, forceRefresh: true) }
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
        }
    }

    // MARK: - Actions

    private func handlePrimaryTap(on item: HNItem) {
        env.markRead(item)
        if env.settings.rowTapBehavior == .openArticle, let url = item.url {
            env.openArticleURL(url)
        } else {
            selectedStoryForThread = item
        }
    }

    private func openThread(for item: HNItem) {
        env.markRead(item)
        selectedStoryForThread = item
    }

    private func swipeAction(for action: AppSettings.StorySwipeAction, item: HNItem) -> NativeSwipeAction? {
        switch action {
        case .none:
            nil
        case .upvote:
            NativeSwipeAction(systemImage: "arrow.up", color: palette.upvote) {
                Task { await env.toggleUpvote(for: item) }
            }
        case .bookmark:
            NativeSwipeAction(
                systemImage: env.bookmarkedIDs.contains(item.id) ? "bookmark.slash" : "bookmark.fill",
                color: Color(hex: 0x10B981)
            ) {
                env.toggleBookmark(for: item)
            }
        case .openComments:
            NativeSwipeAction(systemImage: "bubble.right.fill", color: Color(hex: 0x2563EB)) {
                openThread(for: item)
            }
        case .hide:
            NativeSwipeAction(systemImage: "eye.slash.fill", color: .gray) {
                env.hideItem(item)
            }
        case .share:
            NativeSwipeAction(systemImage: "doc.on.doc", color: Color(hex: 0x6366F1)) {
                PlatformClipboard.copy((item.url ?? item.hnURL).absoluteString)
                env.showToast("Link copied", systemImage: "doc.on.doc", style: .success)
            }
        }
    }

    @ViewBuilder
    private func storyContextMenu(for item: HNItem) -> some View {
        if let url = item.url {
            Button {
                env.markRead(item)
                env.openArticleURL(url)
            } label: {
                Label("Open Article", systemImage: "safari")
            }

            Menu {
                ForEach(HNURLUtilities.ArchiveService.allCases) { service in
                    if let archived = service.archiveURL(for: url) {
                        Button(service.rawValue) {
                            env.openArticleURL(archived)
                        }
                    }
                }
            } label: {
                Label("Open Archived Snapshot", systemImage: "archivebox")
            }
        }

        Button {
            openThread(for: item)
        } label: {
            Label("Open Discussion", systemImage: "bubble.right")
        }

        Divider()

        Button {
            Task { await env.toggleUpvote(for: item) }
        } label: {
            Label(env.upvotedIDs.contains(item.id) ? "Remove Upvote" : "Upvote", systemImage: "arrow.up")
        }

        Button {
            env.toggleBookmark(for: item)
        } label: {
            Label(
                env.bookmarkedIDs.contains(item.id) ? "Remove Bookmark" : "Save Story",
                systemImage: "bookmark"
            )
        }

        ShareLink(item: item.url ?? item.hnURL) {
            Label("Share Link", systemImage: "square.and.arrow.up")
        }

        Divider()

        if let author = item.author {
            Button {
                env.presentedUsername = author
            } label: {
                Label("View \(author)", systemImage: "person")
            }
        }

        if let host = item.rootHost {
            Button(role: .destructive) {
                if !env.settings.mutedDomains.contains(host) {
                    env.settings.mutedDomains.append(host)
                    env.showToast("Muted \(host)", systemImage: "nosign", style: .info)
                }
            } label: {
                Label("Mute \(host)", systemImage: "globe.badge.chevron.backward")
            }
        }

        Button(role: .destructive) {
            env.hideItem(item)
        } label: {
            Label("Hide Story", systemImage: "eye.slash")
        }
    }
}

private struct BlockedPostsSheet: View {
    let viewModel: FeedViewModel
    let onOpenStory: (HNItem) -> Void

    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.dismiss) private var dismiss

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var typography: ThemeTypography {
        ThemeTypography(settings: env.settings)
    }

    private var blocked: [BlockedItem] {
        viewModel.filtered(using: env).blocked
    }

    var body: some View {
        NavigationStack {
            Group {
                if blocked.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "eye")
                            .font(.system(size: 28))
                            .foregroundStyle(palette.secondaryText)
                        Text("No Filtered Stories")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                        Text("All stories in this feed are now visible.")
                            .font(.system(size: 14))
                            .foregroundStyle(palette.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.background.ignoresSafeArea())
                } else {
                    List(blocked) { entry in
                        HStack(alignment: .center, spacing: 12) {
                            Button {
                                onOpenStory(entry.item)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.reason)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                    Text(entry.item.cleanTitle)
                                        .font(typography.storyTitle)
                                        .foregroundStyle(palette.primaryText)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if entry.reason == "Hidden" {
                                Button {
                                    withAnimation(HNMotion.quick) {
                                        env.unhideItem(entry.item.id)
                                    }
                                } label: {
                                    Text("Unhide")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Capsule().fill(palette.accent.opacity(0.14)))
                                }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("unhide-story-\(entry.item.id)")
                            }
                        }
                        .listRowBackground(palette.surface)
                        .listRowSeparatorTint(palette.separator)
                    }
                    #if os(iOS)
                    .listStyle(.insetGrouped)
                    #endif
                    .scrollContentBackground(.hidden)
                    .background(palette.background.ignoresSafeArea())
                }
            }
            .navigationTitle("Filtered Stories")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(palette.background, for: .navigationBar)
            #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .tint(palette.accent)
        .environment(\.colorScheme, palette.isDark ? .dark : .light)
        .presentationBackground(palette.background)
    }
}
