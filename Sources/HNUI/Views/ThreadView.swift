import HNCore
import SwiftUI

/// Ultra-fast discussion screen backed by native 120fps `List` cell recycling,
/// per-comment dividers, native swipe actions, Collapse to Top, floating root-comment
/// navigation, ancestor context peek, Select Text sheet, in-thread search, and replying.
public struct ThreadView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var viewModel: ThreadViewModel
    @State private var hasLoaded = false
    @State private var isStoryHeaderScrolledOff = false

    public init(story: HNItem) {
        _viewModel = State(initialValue: ThreadViewModel(story: story))
    }

    public init(itemID: Int) {
        _viewModel = State(initialValue: ThreadViewModel(itemID: itemID))
    }

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var typography: ThemeTypography {
        ThemeTypography(settings: env.settings)
    }

    private var commentCountTotal: Int {
        if let total = viewModel.engine?.allRows.count, total > 0 {
            return total
        }
        return viewModel.story?.descendants ?? 0
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                palette.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    if viewModel.isSearching {
                        inThreadSearchBar(proxy: proxy)
                    }

                    if viewModel.isLoading && viewModel.story == nil {
                        Spacer()
                        ProgressView("Loading discussion…")
                            .foregroundStyle(palette.secondaryText)
                        Spacer()
                    } else if let error = viewModel.errorMessage, viewModel.story == nil {
                        Spacer()
                        VStack(spacing: 12) {
                            Text(error)
                                .foregroundStyle(palette.secondaryText)
                            Button("Retry") {
                                Task { await viewModel.load(using: env, forceRefresh: true) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.accent)
                        }
                        Spacer()
                    } else {
                        commentList(proxy: proxy)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if env.settings.showJumpToNextRoot, let story = viewModel.story {
                    FloatingComposeButton(palette: palette) {
                        PlatformHaptics.light(enabled: env.settings.hapticsEnabled)
                        openReply(to: story)
                    }
                    .padding(.trailing, 18)
                    .padding(.bottom, 14)
                }
            }
            .navigationTitle("")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 1) {
                            if isStoryHeaderScrolledOff {
                                HStack(spacing: 4) {
                                    Image(systemName: "bubble.right")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(palette.secondaryText)
                                    Text("\(commentCountTotal)")
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(palette.primaryText)
                                        .monospacedDigit()
                                }
                            } else {
                                Text(
                                    "\(commentCountTotal) \(commentCountTotal == 1 ? "Comment" : "Comments")"
                                )
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                                .monospacedDigit()
                                .lineLimit(1)
                            }
                            if viewModel.newCommentCount > 0 {
                                Button {
                                    if let nextID = viewModel.stepNextNewComment() {
                                        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
                                        withAnimation(
                                            HNMotion.adaptive(HNMotion.quick, reduceMotion: reduceMotion)
                                        ) {
                                            proxy.scrollTo(nextID, anchor: .top)
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 3) {
                                        Text("\(viewModel.newCommentCount) New")
                                            .font(.system(size: 11, weight: .semibold))
                                            .monospacedDigit()
                                        Image(systemName: "arrow.down")
                                            .font(.system(size: 8.5, weight: .bold))
                                    }
                                    .foregroundStyle(palette.accent)
                                }
                                .buttonStyle(TactileButtonStyle(pressedScale: 0.94))
                                .accessibilityLabel(
                                    "Jump to next new comment, \(viewModel.newCommentCount) new"
                                )
                            }
                        }
                    }

                    ToolbarItemGroup(placement: .primaryAction) {
                        if isStoryHeaderScrolledOff, let story = viewModel.story, !viewModel.isSearching {
                            if let url = story.url {
                                Button {
                                    env.openArticleURL(url)
                                } label: {
                                    Image(systemName: "safari")
                                        .foregroundStyle(palette.accent)
                                }
                                .accessibilityLabel("Read Article")
                            }

                            Button {
                                Task { await env.toggleUpvote(for: story) }
                            } label: {
                                Image(
                                    systemName: env.upvotedIDs
                                        .contains(story.id) ? "arrow.up.circle.fill" : "arrow.up"
                                )
                                .foregroundStyle(
                                    env.upvotedIDs.contains(story.id) ? palette.upvote : palette.primaryText
                                )
                            }
                            .accessibilityLabel("Upvote story")

                            Button {
                                env.toggleBookmark(for: story)
                            } label: {
                                Image(
                                    systemName: env.bookmarkedIDs
                                        .contains(story.id) ? "bookmark.fill" : "bookmark"
                                )
                                .foregroundStyle(
                                    env.bookmarkedIDs.contains(story.id) ? palette.accent : palette
                                        .primaryText
                                )
                            }
                            .accessibilityLabel("Save story")
                        } else if env.settings.showToolbarSearchIcon || viewModel.isSearching {
                            Button {
                                withAnimation(HNMotion.adaptive(HNMotion.quick, reduceMotion: reduceMotion)) {
                                    viewModel.isSearching.toggle()
                                    if !viewModel.isSearching {
                                        viewModel.searchQuery = ""
                                    }
                                }
                            } label: {
                                Image(
                                    systemName: viewModel
                                        .isSearching ? "xmark.circle.fill" : "magnifyingglass"
                                )
                                .foregroundStyle(palette.primaryText)
                            }
                            .accessibilityLabel("Search in thread")
                        }

                        Menu {
                            if !env.settings.showToolbarSearchIcon || isStoryHeaderScrolledOff {
                                Button {
                                    withAnimation(HNMotion.adaptive(
                                        HNMotion.quick,
                                        reduceMotion: reduceMotion
                                    )) {
                                        viewModel.isSearching.toggle()
                                    }
                                } label: {
                                    Label("Find in Discussion", systemImage: "magnifyingglass")
                                }
                            }
                            if let story = viewModel.story {
                                if let url = story.url {
                                    Button {
                                        env.openArticleURL(url)
                                    } label: {
                                        Label("Read Article", systemImage: "safari")
                                    }
                                }
                                Button {
                                    openReply(to: story)
                                } label: {
                                    Label("Add Comment", systemImage: "bubble.left")
                                }
                                Button {
                                    env.toggleBookmark(for: story)
                                } label: {
                                    Label(
                                        env.bookmarkedIDs.contains(story.id) ? "Unsave Story" : "Save Story",
                                        systemImage: env.bookmarkedIDs
                                            .contains(story.id) ? "bookmark.slash" : "bookmark"
                                    )
                                }
                                ShareLink(item: story.hnURL) {
                                    Label("Share HN Discussion", systemImage: "square.and.arrow.up")
                                }
                                if let articleURL = story.url {
                                    Menu("Archived Snapshot") {
                                        ForEach(HNURLUtilities.ArchiveService.allCases) { service in
                                            if let archived = service.archiveURL(for: articleURL) {
                                                Button(service.rawValue) {
                                                    env.openArticleURL(archived)
                                                }
                                            }
                                        }
                                    }
                                }
                                Divider()
                            }
                            Button {
                                viewModel.collapseAllRoots(haptics: env.settings.hapticsEnabled, env: env)
                            } label: {
                                Label(
                                    "Collapse All Threads",
                                    systemImage: "arrow.down.right.and.arrow.up.left"
                                )
                            }
                            Button {
                                viewModel.expandAll(haptics: env.settings.hapticsEnabled)
                            } label: {
                                Label("Expand All Threads", systemImage: "arrow.up.left.and.arrow.down.right")
                            }
                            Button {
                                Task { await viewModel.load(using: env, forceRefresh: true) }
                            } label: {
                                Label("Refresh Thread", systemImage: "arrow.clockwise")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(palette.primaryText)
                        }
                    }
                }
                .sheet(item: $viewModel.replyTarget) { target in
                    ComposeCommentView(mode: .reply(parent: target)) {
                        Task { await viewModel.load(using: env, forceRefresh: true) }
                    }
                }
                .sheet(item: $viewModel.editTarget) { target in
                    ComposeCommentView(mode: .edit(item: target)) {
                        Task { await viewModel.load(using: env, forceRefresh: true) }
                    }
                }
                .sheet(item: $viewModel.ancestorPeekRow) { row in
                    AncestorContextSheet(
                        targetRow: row,
                        ancestors: viewModel.ancestors(of: row.id),
                        palette: palette,
                        typography: typography,
                        onOpenURL: handleLinkTap
                    )
                }
                .sheet(item: $viewModel.selectTextRow) { row in
                    SelectCommentTextSheet(row: row, palette: palette, typography: typography)
                }
                .task {
                    guard !hasLoaded else { return }
                    hasLoaded = true
                    await viewModel.load(using: env, forceRefresh: false)
                }
                .onChange(of: env.settings.defaultCommentDepthLimit) { _, newLimit in
                    viewModel.updateDepthLimit(newLimit)
                }
        }
    }

    // MARK: - Native 120fps Virtualized Comment List

    private func commentList(proxy: ScrollViewProxy) -> some View {
        List {
            if let story = viewModel.story {
                storyHeader(story)
                    .frame(
                        maxWidth: env.settings.comfortableReadingWidth ? 720 : .infinity,
                        alignment: .leading
                    )
                    .frame(maxWidth: .infinity)
                    .onAppear {
                        withAnimation(HNMotion.adaptive(HNMotion.quick, reduceMotion: reduceMotion)) {
                            isStoryHeaderScrolledOff = false
                        }
                    }
                    .onDisappear {
                        withAnimation(HNMotion.adaptive(HNMotion.quick, reduceMotion: reduceMotion)) {
                            isStoryHeaderScrolledOff = true
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(palette.background)
            }

            if viewModel.isLoading, viewModel.visibleRows.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                        .padding(.vertical, 32)
                    Spacer()
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(palette.background)
            } else if viewModel.visibleRows.isEmpty {
                VStack(spacing: 8) {
                    Text("No comments yet")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                    if let story = viewModel.story {
                        Button("Start the discussion") {
                            openReply(to: story)
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.accent)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(palette.background)
            } else {
                ForEach(viewModel.visibleDisplayRows) { entry in
                    switch entry {
                    case let .comment(row):
                        let isOwn = env.session?.username.lowercased() == row.item.author?.lowercased()
                        CommentRowView(
                            row: row,
                            isCollapsed: viewModel.isCollapsed(row.id),
                            isUpvoted: env.upvotedIDs.contains(row.id),
                            isBookmarked: env.bookmarkedIDs.contains(row.id),
                            isOwnComment: isOwn,
                            railStyle: env.settings.threadRailStyle,
                            newCommentHighlightStyle: env.settings.newCommentHighlightStyle,
                            tintMetadataAccent: env.settings.tintMetadataAccent,
                            dimFlagged: env.settings.dimFlaggedComments,
                            highlightQuery: viewModel.isSearching ? viewModel.searchQuery : nil,
                            palette: palette,
                            typography: typography,
                            onTapCollapse: {
                                guard env.settings.collapseBehavior == .tap else { return }
                                withAnimation(
                                    HNMotion.adaptive(HNMotion.collapse, reduceMotion: reduceMotion)
                                ) {
                                    viewModel.toggleCollapse(
                                        row.id,
                                        haptics: env.settings.hapticLevel == .full,
                                        env: env
                                    )
                                }
                            },
                            onOpenURL: handleLinkTap,
                            onTapAuthor: { username in
                                env.presentedUsername = username
                            },
                            onReply: { openReply(to: row.item) },
                            onUpvote: { Task { await env.toggleUpvote(for: row.item) } },
                            onToggleSave: { env.toggleBookmark(for: row.item) },
                            onPeekAncestors: { viewModel.ancestorPeekRow = row },
                            onSelectText: { viewModel.selectTextRow = row },
                            onCopyText: {
                                PlatformClipboard.copy(HNHTMLParser.plainText(from: row.item.text ?? ""))
                                PlatformHaptics.light(enabled: env.settings.hapticsEnabled)
                                env.showToast("Comment copied", systemImage: "doc.on.doc", style: .success)
                            },
                            onCollapseToTop: { performCollapseToTop(rowID: row.id, proxy: proxy) },
                            onEdit: { viewModel.editTarget = row.item },
                            onDelete: { Task { await viewModel.deleteComment(row.item, using: env) } },
                            onFlag: { Task { await viewModel.flagItem(row.item, using: env) } }
                        )
                        .frame(
                            maxWidth: env.settings.comfortableReadingWidth ? 720 : .infinity,
                            alignment: .leading
                        )
                        .frame(maxWidth: .infinity)
                        .nativeApolloSwipe(
                            leadingShort: NativeSwipeAction(
                                systemImage: "arrow.up",
                                color: palette.upvote
                            ) {
                                Task { await env.toggleUpvote(for: row.item) }
                            },
                            leadingLong: NativeSwipeAction(
                                systemImage: env.bookmarkedIDs
                                    .contains(row.id) ? "bookmark.slash" : "bookmark.fill",
                                color: Color(hex: 0x10B981)
                            ) {
                                env.toggleBookmark(for: row.item)
                            },
                            trailingShort: NativeSwipeAction(
                                systemImage: "arrowshape.turn.up.left.fill",
                                color: Color(hex: 0x2563EB)
                            ) {
                                openReply(to: row.item)
                            },
                            trailingLong: env.settings.collapseBehavior != .off
                                ? NativeSwipeAction(
                                    systemImage: "arrow.up.to.line",
                                    color: Color(hex: 0x7C3AED)
                                ) {
                                    performCollapseToTop(rowID: row.id, proxy: proxy)
                                }
                                : nil,
                            hapticsEnabled: env.settings.hapticsEnabled
                        )
                        .id(row.id)
                        .onAppear {
                            if row.depth == 0 {
                                viewModel.currentTopVisibleCommentID = row.id
                            }
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(palette.background)

                    case let .loadMoreReplies(parentID, depth, hiddenCount):
                        loadMoreRepliesRow(parentID: parentID, depth: depth, hiddenCount: hiddenCount)
                            .frame(
                                maxWidth: env.settings.comfortableReadingWidth ? 720 : .infinity,
                                alignment: .leading
                            )
                            .frame(maxWidth: .infinity)
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                            .listRowBackground(palette.background)
                    }
                }

                // Bottom breathing space so FloatingComposeButton never covers the last comment
                Color.clear
                    .frame(height: 84)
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
            await viewModel.load(using: env, forceRefresh: true)
        }
    }

    private func loadMoreRepliesRow(parentID: Int, depth: Int, hiddenCount: Int) -> some View {
        let capped = min(depth, 6)
        let indent = CGFloat(capped) * typography.commentIndentStep
        let showRail = capped > 0 && env.settings.threadRailStyle != .off
        let label = hiddenCount == 1 ? "1 more reply" : "\(hiddenCount) more replies"

        return Button {
            withAnimation(HNMotion.adaptive(HNMotion.collapse, reduceMotion: reduceMotion)) {
                viewModel.revealHiddenReplies(
                    under: parentID,
                    haptics: env.settings.hapticsEnabled
                )
            }
        } label: {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.accent)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.accent.opacity(0.8))
            }
            .padding(.leading, showRail ? 11.5 : 0)
            .overlay(alignment: .leading) {
                if showRail {
                    RoundedRectangle(cornerRadius: 0.75, style: .continuous)
                        .fill(palette.depthGuideColor(for: depth, style: env.settings.threadRailStyle))
                        .frame(width: 1.5)
                        .padding(.vertical, 2)
                }
            }
            .padding(.vertical, 10)
            .padding(.leading, 16 + indent)
            .padding(.trailing, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.background)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                    .padding(.leading, 16 + indent)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Load \(label)")
    }

    private func performCollapseToTop(rowID: Int, proxy: ScrollViewProxy) {
        withAnimation(HNMotion.adaptive(HNMotion.collapse, reduceMotion: reduceMotion)) {
            if let rootID = viewModel.collapseToTop(
                for: rowID,
                haptics: env.settings.hapticsEnabled,
                env: env
            ) {
                viewModel.currentTopVisibleCommentID = rootID
                proxy.scrollTo(rootID, anchor: .top)
            }
        }
    }

    // MARK: - Story Header

    private func storyHeader(_ story: HNItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let domain = story.displayDomain {
                HStack(spacing: 6) {
                    if env.settings.siteIconStyle != .off, let host = story.rootHost {
                        FaviconView(
                            host: host,
                            palette: palette,
                            style: env.settings.siteIconStyle,
                            colorMode: env.settings.siteIconColorMode
                        )
                    }
                    Text(domain)
                        .font(typography.metadata)
                        .foregroundStyle(palette.secondaryText)
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(story.cleanTitle)
                    .font(typography.storyHeaderTitle)
                    .foregroundStyle(palette.primaryText)
                    .lineSpacing(2)
                    .textSelection(.enabled)

                if env.settings.storyLayoutStyle != .compact, let articleURL = story.url {
                    ArticlePreviewImageView(
                        articleURL: articleURL,
                        height: 192,
                        cornerRadius: 14,
                        topPadding: 12,
                        palette: palette,
                        onTap: {
                            env.openArticleURL(articleURL)
                        }
                    )
                }
            }

            HStack(spacing: 10) {
                HStack(spacing: 3) {
                    Image(systemName: env.upvotedIDs.contains(story.id) ? "arrow.up.circle.fill" : "arrow.up")
                        .font(.system(size: 11, weight: .semibold))
                    Text("\(story.score + (env.upvotedIDs.contains(story.id) ? 1 : 0))")
                        .monospacedDigit()
                }
                .foregroundStyle(env.upvotedIDs.contains(story.id) ? palette.upvote : palette.secondaryText)

                if let author = story.author {
                    Button {
                        env.presentedUsername = author
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "person")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                            Text(author)
                                .foregroundStyle(palette.primaryText)
                                .fontWeight(.medium)
                        }
                    }
                    .buttonStyle(.borderless)
                }

                HStack(spacing: 3) {
                    Image(systemName: "clock")
                        .font(.system(size: 10.5, weight: .medium))
                    Text(story.relativeAge())
                        .monospacedDigit()
                }
                .foregroundStyle(palette.tertiaryText)
            }
            .font(typography.metadata)

            if let text = story.text, !text.isEmpty {
                RichTextView(
                    blocks: HNHTMLParser.parse(text),
                    palette: palette,
                    typography: typography,
                    onOpenURL: handleLinkTap
                )
                .padding(.top, 4)
            }

            HStack(spacing: 10) {
                if let url = story.url {
                    Button {
                        env.openArticleURL(url)
                    } label: {
                        Label("Read Article", systemImage: "safari")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Capsule().fill(palette.accent))
                    }
                    .buttonStyle(.borderless)
                }

                actionPill(
                    icon: env.upvotedIDs.contains(story.id) ? "arrow.up.circle.fill" : "arrow.up",
                    active: env.upvotedIDs.contains(story.id),
                    tint: palette.upvote,
                    label: "Upvote"
                ) {
                    Task { await env.toggleUpvote(for: story) }
                }

                actionPill(
                    icon: env.bookmarkedIDs.contains(story.id) ? "bookmark.fill" : "bookmark",
                    active: env.bookmarkedIDs.contains(story.id),
                    tint: palette.accent,
                    label: "Save"
                ) {
                    env.toggleBookmark(for: story)
                }

                actionPill(
                    icon: "arrowshape.turn.up.left",
                    active: false,
                    tint: palette.primaryText,
                    label: "Comment"
                ) {
                    openReply(to: story)
                }

                ShareLink(item: story.url ?? story.hnURL) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 38, height: 36)
                        .background(Capsule().fill(palette.surface))
                }
                .buttonStyle(.borderless)

                Spacer()
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.separator)
                .frame(height: 0.5)
        }
    }

    private func actionPill(
        icon: String,
        active: Bool,
        tint: Color,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active ? tint : palette.secondaryText)
                .frame(width: 38, height: 36)
                .background(Capsule().fill(palette.surface))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    // MARK: - In-Thread Search Bar

    private func inThreadSearchBar(proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.secondaryText)
                .font(.system(size: 13))
            TextField("Find in discussion…", text: $viewModel.searchQuery)
                .font(.system(size: 14))
                .textFieldStyle(.plain)
            if !viewModel.searchMatchIDs.isEmpty {
                Text("\(viewModel.activeMatchIndex + 1)/\(viewModel.searchMatchIDs.count)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
                    .monospacedDigit()
                Button {
                    if let target = viewModel.stepSearchMatch(delta: -1) {
                        withAnimation { proxy.scrollTo(target, anchor: .center) }
                    }
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.plain)
                Button {
                    if let target = viewModel.stepSearchMatch(delta: 1) {
                        withAnimation { proxy.scrollTo(target, anchor: .center) }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(palette.surface)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.separator).frame(height: 0.5)
        }
    }

    // MARK: - Helpers

    private func openReply(to item: HNItem) {
        guard env.session != nil else {
            env.presentAuth(mode: .signIn)
            env.showToast(
                "Sign in to comment on Hacker News",
                systemImage: "person.crop.circle",
                style: .info
            )
            return
        }
        viewModel.replyTarget = item
    }

    private func handleLinkTap(_ url: URL) {
        if env.settings.openHNLinksInApp, let target = HNURLUtilities.parseDeepLink(from: url) {
            switch target {
            case let .item(hnID):
                env.deepLinkedStoryID = hnID
            case let .user(username):
                env.presentedUsername = username
            case let .feed(feed):
                env.deepLinkedFeed = feed
            }
        } else {
            env.openArticleURL(url)
        }
    }
}

private struct AncestorContextSheet: View {
    let targetRow: FlatCommentRow
    let ancestors: [FlatCommentRow]
    let palette: ThemePalette
    let typography: ThemeTypography
    let onOpenURL: (URL) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(ancestors + [targetRow]) { row in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(row.item.author ?? "[deleted]")
                                    .font(typography.metadataBold)
                                    .foregroundStyle(
                                        row.id == targetRow.id ? palette.accent : palette
                                            .primaryText
                                    )
                                Text(row.item.relativeAge())
                                    .font(typography.metadata)
                                    .foregroundStyle(palette.tertiaryText)
                            }
                            RichTextView(
                                blocks: row.blocks,
                                palette: palette,
                                typography: typography,
                                onOpenURL: onOpenURL
                            )
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(row.id == targetRow.id ? palette.elevatedSurface : palette.surface)
                        )
                    }
                }
                .padding(16)
            }
            .background(palette.background)
            .navigationTitle("Parent Context")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

private struct SelectCommentTextSheet: View {
    let row: FlatCommentRow
    let palette: ThemePalette
    let typography: ThemeTypography

    @Environment(\.dismiss) private var dismiss

    private var plainText: String {
        HNHTMLParser.plainText(from: row.item.text ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(plainText)
                    .font(typography.commentBody)
                    .foregroundStyle(palette.primaryText)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
            }
            .background(palette.background)
            .navigationTitle(row.item.author ?? "Select Text")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Copy All") {
                            PlatformClipboard.copy(plainText)
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}
