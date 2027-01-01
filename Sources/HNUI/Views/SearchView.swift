import HNCore
import SwiftUI

/// Instant Algolia-powered Hacker News search with ergonomic 44pt filter controls,
/// tappable quick filters, and an interactive Hacker News search syntax guide.
public struct SearchView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var viewModel = SearchViewModel()
    @State private var selectedThread: HNItem?
    @State private var isShowingSyntaxGuide = false

    public init() {}

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var typography: ThemeTypography {
        ThemeTypography(settings: env.settings)
    }

    private struct QuickSearchPreset: Identifiable {
        let id: String
        let title: String
        let token: String
        let icon: String
        let description: String
        let autoRun: Bool
    }

    private static let quickPresets: [QuickSearchPreset] = [
        QuickSearchPreset(
            id: "story",
            title: "Stories",
            token: "#story",
            icon: "doc.text",
            description: "Stories only",
            autoRun: true
        ),
        QuickSearchPreset(
            id: "comment",
            title: "Comments",
            token: "#comment",
            icon: "bubble.left.and.bubble.right",
            description: "Comments only",
            autoRun: true
        ),
        QuickSearchPreset(
            id: "ask",
            title: "Ask HN",
            token: "#ask_hn",
            icon: "questionmark.bubble",
            description: "Ask HN threads",
            autoRun: true
        ),
        QuickSearchPreset(
            id: "show",
            title: "Show HN",
            token: "#show_hn",
            icon: "sparkles",
            description: "Show HN launches",
            autoRun: true
        ),
        QuickSearchPreset(
            id: "poll",
            title: "Polls",
            token: "#poll",
            icon: "chart.bar",
            description: "Polls only",
            autoRun: true
        ),
        QuickSearchPreset(
            id: "job",
            title: "Jobs",
            token: "#job",
            icon: "briefcase",
            description: "YC Jobs only",
            autoRun: true
        ),
        QuickSearchPreset(
            id: "date",
            title: "Newest",
            token: "@date",
            icon: "clock",
            description: "Sort newest first",
            autoRun: true
        ),
        QuickSearchPreset(
            id: "points",
            title: "200+ Points",
            token: "points>200",
            icon: "arrow.up.circle",
            description: "Minimum points threshold",
            autoRun: true
        ),
    ]

    private static let syntaxOperators: [(token: String, description: String)] = [
        ("#story", "Stories only"),
        ("#comment", "Comments only"),
        ("#story #comment", "Both stories and comments"),
        ("#poll", "Polls only"),
        ("#ask_hn", "Ask HN discussions only"),
        ("#show_hn", "Show HN launches only"),
        ("#job", "YC Jobs only"),
        ("@date", "Sort results newest first"),
        ("@username", "Filter by author (or by:username)"),
        ("points>100", "Minimum points threshold"),
    ]

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                filterBar
                Divider().overlay(palette.separator)
                contentBody
            }
            .background(palette.background)
            .navigationTitle("Search")
            #if os(iOS)
                .searchable(
                    text: $viewModel.queryText,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Stories, comments, #poll, @user, points>100"
                )
            #else
                .searchable(
                    text: $viewModel.queryText,
                    prompt: "Stories, comments, #poll, @user, points>100"
                )
            #endif
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
                            isShowingSyntaxGuide = true
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                        }
                        .accessibilityLabel("Search syntax guide")
                    }
                }
                .sheet(isPresented: $isShowingSyntaxGuide) {
                    SearchSyntaxGuideSheet(
                        operators: Self.syntaxOperators,
                        palette: palette
                    ) { token in
                        isShowingSyntaxGuide = false
                        insertToken(token, autoRun: !token.contains("username"))
                    }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                }
                .onChange(of: viewModel.queryText) { _, _ in
                    viewModel.scheduleSearch(using: env)
                }
                .onSubmit(of: .search) {
                    Task { await viewModel.submitImmediate(using: env) }
                }
                .navigationDestination(item: $selectedThread) { item in
                    ThreadView(itemID: item.storyID ?? item.id)
                }
                .task {
                    await viewModel.loadHistory(using: env)
                }
        }
    }

    // MARK: - Ergonomic 44pt Filter Controls

    private var filterBar: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(HNSearchQuery.KindFilter.allCases) { kind in
                    Button {
                        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
                        viewModel.kind = kind
                        Task { await viewModel.submitImmediate(using: env) }
                    } label: {
                        Label(
                            kind.title,
                            systemImage: kind == viewModel.kind ? "checkmark" : kind.systemImage
                        )
                    }
                }
            } label: {
                filterPill(
                    viewModel.kind.title,
                    icon: viewModel.kind.systemImage,
                    active: viewModel.kind != .story
                )
            }
            .accessibilityLabel("Filter type: \(viewModel.kind.title)")

            Menu {
                ForEach(HNSearchQuery.SortOrder.allCases) { sort in
                    Button {
                        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
                        viewModel.sort = sort
                        Task { await viewModel.submitImmediate(using: env) }
                    } label: {
                        Label(
                            sort.title,
                            systemImage: sort == viewModel.sort ? "checkmark" : "arrow.up.arrow.down"
                        )
                    }
                }
            } label: {
                filterPill(
                    viewModel.sort.title,
                    icon: "arrow.up.arrow.down",
                    active: viewModel.sort == .date
                )
            }
            .accessibilityLabel("Sort order: \(viewModel.sort.title)")

            Menu {
                ForEach(HNSearchQuery.TimeRange.allCases) { range in
                    Button {
                        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
                        viewModel.timeRange = range
                        Task { await viewModel.submitImmediate(using: env) }
                    } label: {
                        Label(
                            range.title,
                            systemImage: range == viewModel.timeRange ? "checkmark" : "calendar"
                        )
                    }
                }
            } label: {
                filterPill(
                    viewModel.timeRange.title,
                    icon: "calendar",
                    active: viewModel.timeRange != .allTime
                )
            }
            .accessibilityLabel("Time range: \(viewModel.timeRange.title)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.background)
    }

    private func filterPill(_ title: String, icon: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Image(systemName: "chevron.down")
                .font(.system(size: 9.5, weight: .bold))
                .opacity(0.75)
        }
        .foregroundStyle(active ? palette.accent : palette.primaryText)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(active ? palette.accent.opacity(0.14) : palette.surface)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(active ? palette.accent.opacity(0.35) : palette.separator, lineWidth: 0.75)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    // MARK: - Search Results & Landing

    @ViewBuilder
    private var contentBody: some View {
        if viewModel.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            emptySearchLanding
        } else if viewModel.isSearching && viewModel.results.isEmpty {
            VStack {
                Spacer()
                ProgressView("Searching Hacker News…")
                    .foregroundStyle(palette.secondaryText)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else if let error = viewModel.errorMessage, viewModel.results.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                Text(error)
                    .foregroundStyle(palette.secondaryText)
                Button("Retry") {
                    Task { await viewModel.submitImmediate(using: env) }
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                Spacer()
            }
        } else if viewModel.results.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 28))
                    .foregroundStyle(palette.tertiaryText)
                Text("No results found")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            List {
                ForEach(Array(viewModel.results.enumerated()), id: \.element.id) { index, item in
                    VStack(spacing: 0) {
                        if item.kind == .comment {
                            commentHitRow(item)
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
                    .onAppear {
                        if index >= viewModel.results.count - 5 {
                            Task { await viewModel.loadMore(using: env) }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollContentBackground(.hidden)
            .trackScrollDistance { delta in
                env.addScrollDistance(points: delta)
            }
        }
    }

    private func commentHitRow(_ item: HNItem) -> some View {
        Button {
            selectedThread = item
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let title = item.title, !title.isEmpty {
                    Text(HNHTMLParser.decodeEntities(title))
                        .font(typography.metadataBold)
                        .foregroundStyle(palette.accent)
                        .lineLimit(1)
                }
                Text(HNHTMLParser.plainText(from: item.text ?? ""))
                    .font(typography.commentBody)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(4)
                HStack(spacing: 8) {
                    if let author = item.author {
                        Text(author).fontWeight(.medium)
                    }
                    Text(item.relativeAge())
                }
                .font(typography.metadata)
                .foregroundStyle(palette.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptySearchLanding: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Quick Filters")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)

                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2),
                        alignment: .leading,
                        spacing: 8
                    ) {
                        ForEach(Self.quickPresets) { preset in
                            Button {
                                insertToken(preset.token, autoRun: preset.autoRun)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: preset.icon)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .frame(width: 20)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(preset.title)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(palette.primaryText)
                                            .lineLimit(1)
                                        Text(preset.token)
                                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                                            .foregroundStyle(palette.tertiaryText)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(palette.surface)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(palette.separator, lineWidth: 0.5)
                                }
                            }
                            .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
                            .accessibilityLabel("\(preset.title), \(preset.token)")
                        }
                    }
                }

                if !viewModel.recentQueries.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Recent")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.secondaryText)
                            Spacer()
                            Button("Clear") {
                                Task { await viewModel.clearHistory(using: env) }
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.accent)
                        }

                        ForEach(viewModel.recentQueries, id: \.self) { recent in
                            Button {
                                viewModel.queryText = recent
                                Task { await viewModel.submitImmediate(using: env) }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "clock")
                                        .font(.system(size: 13))
                                        .foregroundStyle(palette.tertiaryText)
                                    Text(recent)
                                        .font(.system(size: 15))
                                        .foregroundStyle(palette.primaryText)
                                    Spacer()
                                }
                                .frame(minHeight: 38)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Search Operators")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                        Spacer()
                        Text("Tap to insert")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.tertiaryText)
                    }

                    ForEach(Self.syntaxOperators, id: \.token) { op in
                        Button {
                            insertToken(op.token, autoRun: !op.token.contains("username"))
                        } label: {
                            shortcutRow(op.token, description: op.description)
                        }
                        .buttonStyle(TactileButtonStyle(pressedScale: 0.98))
                    }
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(palette.surface)
                )
            }
            .padding(16)
        }
    }

    private func shortcutRow(_ token: String, description: String) -> some View {
        HStack(spacing: 12) {
            Text(token)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(width: 128, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(palette.elevatedSurface)
                )
            Text(description)
                .font(.system(size: 13.5))
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "plus.circle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.tertiaryText)
        }
        .frame(minHeight: 36)
        .contentShape(Rectangle())
    }

    private func insertToken(_ rawToken: String, autoRun: Bool) {
        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
        let insertValue = rawToken == "@username" ? "@" : rawToken
        let trimmed = viewModel.queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            viewModel.queryText = insertValue + (rawToken == "@username" ? "" : " ")
        } else if !trimmed.lowercased().contains(insertValue.lowercased()) {
            viewModel.queryText = "\(trimmed) \(insertValue)" + (rawToken == "@username" ? "" : " ")
        }
        if autoRun {
            Task { await viewModel.submitImmediate(using: env) }
        }
    }
}

private struct SearchSyntaxGuideSheet: View {
    let operators: [(token: String, description: String)]
    let palette: ThemePalette
    let onSelectToken: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(operators, id: \.token) { op in
                        Button {
                            onSelectToken(op.token)
                        } label: {
                            HStack(spacing: 12) {
                                Text(op.token)
                                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(palette.accent.opacity(0.14))
                                    )
                                Text(op.description)
                                    .font(.system(size: 14))
                                    .foregroundStyle(palette.primaryText)
                                Spacer()
                                Image(systemName: "plus.circle")
                                    .font(.system(size: 15))
                                    .foregroundStyle(palette.tertiaryText)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Text("Tap any filter to add it to your search")
                } footer: {
                    Text("Combine operators freely, e.g. \"#story @pg points>200\" or \"#poll @date\".")
                }
            }
            .navigationTitle("Search Syntax")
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
