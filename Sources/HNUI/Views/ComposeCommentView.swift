import HNCore
import SwiftUI

/// Focused comment reply & edit sheet with collapsible parent context,
/// Hacker News formatting bar (italic, code, quote), and auto-saved drafts.
public struct ComposeCommentView: View {
    public enum Mode: Sendable {
        case reply(parent: HNItem)
        case edit(item: HNItem)
    }

    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.dismiss) private var dismiss

    public let mode: Mode
    public let onPosted: () -> Void

    @State private var text = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    public init(mode: Mode, onPosted: @escaping () -> Void = {}) {
        self.mode = mode
        self.onPosted = onPosted
    }

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var draftKey: String {
        switch mode {
        case let .reply(parent): "comment:\(parent.id)"
        case let .edit(item): "edit:\(item.id)"
        }
    }

    private var navigationTitleText: String {
        switch mode {
        case let .reply(parent):
            if let author = parent.author {
                "Reply to \(author)"
            } else {
                "Reply"
            }
        case .edit:
            "Edit Comment"
        }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if case let .reply(parent) = mode {
                    parentPreview(parent)
                    Divider().overlay(palette.separator)
                }

                // Lightweight HN formatting bar
                HStack(spacing: 16) {
                    formatButton("Italic", icon: "italic") {
                        text += text.isEmpty ? "*italic*" : " *italic*"
                    }
                    formatButton("Code", icon: "chevron.left.forwardslash.chevron.right") {
                        text += text.isEmpty ? "  code" : "\n\n  code"
                    }
                    formatButton("Quote", icon: "text.quote") {
                        text += text.isEmpty ? "> " : "\n\n> "
                    }
                    Spacer()
                    Text("\(text.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.tertiaryText)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(palette.surface)

                Divider().overlay(palette.separator)

                TextEditor(text: $text)
                    .font(.system(size: 16))
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(palette.background)

                if let errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(errorMessage)
                            .font(.callout)
                        Spacer()
                    }
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.red.opacity(0.08))
                }
            }
            .background(palette.background)
            .navigationTitle(navigationTitleText)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            saveDraftIfNeeded()
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Button(isEditMode ? "Save" : "Post") {
                                Task { await submit() }
                            }
                            .fontWeight(.semibold)
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
                .task {
                    switch mode {
                    case .reply:
                        if let saved = await env.repository.store.loadDraft(key: draftKey) {
                            text = saved.text
                        }
                    case let .edit(item):
                        text = HNHTMLParser.plainText(from: item.text ?? "")
                    }
                }
                .onChange(of: text) { _, _ in
                    if !isEditMode { saveDraftIfNeeded() }
                }
        }
        .tint(palette.accent)
    }

    private var isEditMode: Bool {
        if case .edit = mode { return true }
        return false
    }

    private func parentPreview(_ parent: HNItem) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if let title = parent.title, !title.isEmpty {
                    Text(HNHTMLParser.decodeEntities(title))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                }
                if let html = parent.text, !html.isEmpty {
                    Text(HNHTMLParser.plainText(from: html))
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(5)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(maxHeight: 110)
        .background(palette.surface.opacity(0.65))
    }

    private func formatButton(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(label)
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(palette.secondaryText)
        }
        .buttonStyle(.plain)
    }

    private func saveDraftIfNeeded() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = SQLiteStore.Draft(key: draftKey, text: text)
        Task {
            if !trimmed.isEmpty {
                try? await env.repository.store.saveDraft(draft)
            } else {
                try? await env.repository.store.deleteDraft(key: draftKey)
            }
            await env.refreshDrafts()
        }
    }

    private func submit() async {
        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            switch mode {
            case let .reply(parent):
                try await env.repository.postComment(parentID: parent.id, text: text)
                try? await env.repository.store.deleteDraft(key: draftKey)
                await env.refreshDrafts()
                PlatformHaptics.success(enabled: env.settings.hapticsEnabled)
                env.showToast("Comment posted", systemImage: "bubble.left.fill", style: .success)
            case let .edit(item):
                try await env.repository.editItem(itemID: item.id, newText: text)
                PlatformHaptics.success(enabled: env.settings.hapticsEnabled)
                env.showToast("Comment updated", systemImage: "checkmark.circle.fill", style: .success)
            }
            onPosted()
            dismiss()
        } catch {
            PlatformHaptics.error(enabled: env.settings.hapticsEnabled)
            errorMessage = error.localizedDescription
        }
    }
}
