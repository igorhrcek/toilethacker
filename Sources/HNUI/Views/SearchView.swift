import HNCore
import SwiftUI

/// Instant Algolia-powered Hacker News search with clean filter chips and syntax shortcuts.
public struct SearchView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var viewModel = SearchViewModel()
    @State private var selectedThread: HNItem?

    public init() {}

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var typography: ThemeTypography {
        ThemeTypography(settings: env.settings)
    }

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
                    prompt: "Stories, comments, by:user, points>100"
                )
            #else
                .searchable(text: $viewModel.queryText, prompt: "Stories, comments, by:user, points>100")
            #endif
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

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(HNSearchQuery.KindFilter.allCases) { kind in
                        Button(kind.title) {
                            viewModel.kind = kind
                            Task { await viewModel.submitImmediate(using: env) }
                        }
                    }
                } label: {
                    chipLabel(viewModel.kind.title, icon: "doc.text", active: viewModel.kind != .story)
                }

                Menu {
                    ForEach(HNSearchQuery.SortOrder.allCases) { sort in
                        Button(sort.title) {
                            viewModel.sort = sort
                            Task { await viewModel.submitImmediate(using: env) }
                        }
                    }
                } label: {
                    chipLabel(
                        viewModel.sort.title,
                        icon: "arrow.up.arrow.down",
                        active: viewModel.sort == .date
                    )
                }

                Menu {
                    ForEach(HNSearchQuery.TimeRange.allCases) { range in
                        Button(range.title) {
                            viewModel.timeRange = range
                            Task { await viewModel.submitImmediate(using: env) }
                        }
                    }
                } label: {
                    chipLabel(
                        viewModel.timeRange.title,
                        icon: "calendar",
                        active: viewModel.timeRange != .allTime
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(palette.background)
    }

    private func chipLabel(_ title: String, icon: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(active ? palette.accent : palette.primaryText)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(
            Capsule().fill(active ? palette.accent.opacity(0.14) : palette.surface)
        )
    }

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
                if !viewModel.recentQueries.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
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
                                HStack {
                                    Image(systemName: "clock")
                                        .font(.system(size: 13))
                                        .foregroundStyle(palette.tertiaryText)
                                    Text(recent)
                                        .font(.system(size: 15))
                                        .foregroundStyle(palette.primaryText)
                                    Spacer()
                                }
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Power Search Shortcuts")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                    shortcutRow("by:pg", description: "Filter by Hacker News author")
                    shortcutRow("points>200", description: "Minimum points threshold")
                    shortcutRow("@date", description: "Sort results newest first")
                    shortcutRow("#comment", description: "Search comments instead of stories")
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.surface)
                )
            }
            .padding(16)
        }
    }

    private func shortcutRow(_ token: String, description: String) -> some View {
        HStack(spacing: 12) {
            Text(token)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .frame(width: 102, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.elevatedSurface)
                )
            Text(description)
                .font(.system(size: 13))
                .foregroundStyle(palette.secondaryText)
            Spacer()
        }
    }
}
