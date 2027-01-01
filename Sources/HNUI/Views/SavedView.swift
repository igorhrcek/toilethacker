import HNCore
import SwiftUI

/// Clean Saved hub combining Bookmarks, Reading History, and Auto-Saved Drafts,
/// plus 1-tap JSON backup & HACK-compatible import.
public struct SavedView: View {
    public enum Segment: String, CaseIterable, Identifiable {
        case bookmarks = "Saved"
        case history = "History"
        case drafts = "Drafts"

        public var id: String { rawValue }
    }

    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var segment: Segment = .bookmarks
    @State private var selectedStory: HNItem?
    @State private var isShowingImportExport = false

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
                Picker("Section", selection: $segment) {
                    ForEach(Segment.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider().overlay(palette.separator)

                switch segment {
                case .bookmarks:
                    bookmarksList
                case .history:
                    historyList
                case .drafts:
                    draftsList
                }
            }
            .background(palette.background)
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            isShowingImportExport = true
                        } label: {
                            Label("Import / Export JSON", systemImage: "arrow.up.arrow.down.circle")
                        }
                        if segment == .history, !env.readHistory.isEmpty {
                            Button(role: .destructive) {
                                Task { await env.clearReadHistory() }
                            } label: {
                                Label("Clear Reading History", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(palette.primaryText)
                    }
                }
            }
            .navigationDestination(item: $selectedStory) { story in
                ThreadView(itemID: story.storyID ?? story.parentID ?? story.id)
            }
            .sheet(isPresented: $isShowingImportExport) {
                ImportExportSheet()
            }
        }
    }

    @ViewBuilder
    private var bookmarksList: some View {
        if env.bookmarks.isEmpty {
            emptyState(
                icon: "bookmark",
                title: "No saved stories yet",
                subtitle: "Swipe left on any story or tap the bookmark icon in a thread to save it offline."
            )
        } else {
            List {
                ForEach(env.bookmarks) { entry in
                    VStack(spacing: 0) {
                        if entry.item.kind == .comment {
                            savedCommentRow(entry.item)
                        } else {
                            StoryRowView(
                                item: entry.item,
                                isRead: false,
                                isUpvoted: env.upvotedIDs.contains(entry.item.id),
                                isBookmarked: true,
                                siteIconStyle: env.settings.siteIconStyle,
                                siteIconColorMode: env.settings.siteIconColorMode,
                                layoutStyle: env.settings.storyLayoutStyle,
                                cleanPrefixes: env.settings.cleanStoryPrefixes,
                                tintMetadataAccent: env.settings.tintMetadataAccent,
                                palette: palette,
                                typography: typography,
                                onTapStory: {
                                    if let url = entry.item.url, env.settings.rowTapBehavior == .openArticle {
                                        env.openArticleURL(url)
                                    } else {
                                        selectedStory = entry.item
                                    }
                                },
                                onTapComments: {
                                    selectedStory = entry.item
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
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            env.toggleBookmark(for: entry.item)
                        } label: {
                            Label("Remove", systemImage: "bookmark.slash")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder
    private var historyList: some View {
        if env.readHistory.isEmpty {
            emptyState(
                icon: "clock",
                title: "No reading history",
                subtitle: "Stories and discussions you open will appear here."
            )
        } else {
            List {
                ForEach(env.readHistory) { entry in
                    VStack(spacing: 0) {
                        StoryRowView(
                            item: entry.item,
                            isRead: false,
                            isUpvoted: env.upvotedIDs.contains(entry.item.id),
                            isBookmarked: env.bookmarkedIDs.contains(entry.item.id),
                            siteIconStyle: env.settings.siteIconStyle,
                            siteIconColorMode: env.settings.siteIconColorMode,
                            layoutStyle: env.settings.storyLayoutStyle,
                            cleanPrefixes: env.settings.cleanStoryPrefixes,
                            tintMetadataAccent: env.settings.tintMetadataAccent,
                            palette: palette,
                            typography: typography,
                            onTapStory: {
                                if let url = entry.item.url, env.settings.rowTapBehavior == .openArticle {
                                    env.openArticleURL(url)
                                } else {
                                    selectedStory = entry.item
                                }
                            },
                            onTapComments: {
                                selectedStory = entry.item
                            }
                        )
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
        }
    }

    @ViewBuilder
    private var draftsList: some View {
        if env.drafts.isEmpty {
            emptyState(
                icon: "doc.text",
                title: "No saved drafts",
                subtitle: "Unfinished posts and replies are automatically saved here so you never lose your writing."
            )
        } else {
            List {
                ForEach(env.drafts) { draft in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(draft.key == "story" ? "Story Draft" : "Reply Draft")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        if !draft.title.isEmpty {
                            Text(draft.title)
                                .font(typography.storyTitle)
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                        }
                        if !draft.text.isEmpty {
                            Text(draft.text)
                                .font(typography.commentBody)
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(3)
                        }
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(palette.background)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            Task { await env.deleteDraft(key: draft.key) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private func savedCommentRow(_ item: HNItem) -> some View {
        Button {
            selectedStory = item
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "bubble.left.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(palette.accent)
                    Text(item.author ?? "Comment")
                        .font(typography.metadataBold)
                        .foregroundStyle(palette.primaryText)
                    Text(item.relativeAge())
                        .font(typography.metadata)
                        .foregroundStyle(palette.tertiaryText)
                    Spacer()
                }
                Text(HNHTMLParser.plainText(from: item.text ?? ""))
                    .font(typography.commentBody)
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 30))
                .foregroundStyle(palette.tertiaryText)
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.primaryText)
            Text(subtitle)
                .font(.system(size: 14))
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

public struct ImportExportSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    @State private var jsonBuffer = ""
    @State private var isImporting = false

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section("Export Backup") {
                    Button {
                        Task {
                            if let json = await env.exportBackupString() {
                                PlatformClipboard.copy(json)
                                env.showToast(
                                    "Backup JSON copied to clipboard",
                                    systemImage: "doc.on.doc",
                                    style: .success
                                )
                            }
                        }
                    } label: {
                        Label("Copy Backup JSON to Clipboard", systemImage: "square.and.arrow.up")
                    }
                }

                Section {
                    TextEditor(text: $jsonBuffer)
                        .font(.system(size: 12.5, design: .monospaced))
                        .frame(minHeight: 150)
                    Button {
                        isImporting = true
                        Task {
                            await env.importBackupString(jsonBuffer)
                            isImporting = false
                            dismiss()
                        }
                    } label: {
                        if isImporting {
                            ProgressView()
                        } else {
                            Label("Import JSON", systemImage: "square.and.arrow.down")
                        }
                    }
                    .disabled(
                        jsonBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                            .isEmpty || isImporting
                    )
                } header: {
                    Text("Import")
                } footer: {
                    Text(
                        "Paste a Toilet Hacker backup JSON or a HACK favorites ID array like [41234567, 41234890]."
                    )
                }
            }
            .navigationTitle("Backup & Import")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }
}
