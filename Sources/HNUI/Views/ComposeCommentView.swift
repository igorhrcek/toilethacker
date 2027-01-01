import HNCore
import SwiftUI

/// Sleek Octal-style half-sheet Reply / Add Comment / Edit composer with parent context,
/// circular close & pill Send header, auto-focused editor, formatting chips, and auto-saved drafts.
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
    @FocusState private var isEditorFocused: Bool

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

    private var isEditMode: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var sheetTitle: String {
        switch mode {
        case let .reply(parent):
            parent.kind == .comment ? "Reply" : "Add Comment"
        case .edit:
            "Edit Comment"
        }
    }

    private var canSubmit: Bool {
        !isSubmitting && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Crisp half-sheet header: true centered title independent of button widths
            ZStack {
                Text(sheetTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.primaryText)

                HStack {
                    Button {
                        saveDraftIfNeeded()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(palette.surface))
                    }
                    .buttonStyle(TactileButtonStyle(pressedScale: 0.94))
                    .accessibilityLabel("Close")

                    Spacer()

                    Button {
                        Task { await submit() }
                    } label: {
                        Group {
                            if isSubmitting {
                                ProgressView()
                                    .tint(.white)
                                    .scaleEffect(0.8)
                            } else {
                                Text(isEditMode ? "Save" : "Send")
                                    .font(.system(size: 14.5, weight: .semibold))
                            }
                        }
                        .foregroundStyle(canSubmit ? Color.white : palette.tertiaryText)
                        .frame(minWidth: 66, minHeight: 34)
                        .padding(.horizontal, 12)
                        .background(
                            Capsule(style: .continuous)
                                .fill(canSubmit ? palette.accent : palette.elevatedSurface)
                        )
                    }
                    .buttonStyle(TactileButtonStyle())
                    .disabled(!canSubmit)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 12)

            if case let .reply(parent) = mode {
                parentContext(parent)
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                    .padding(.horizontal, 16)
            }

            // Clean borderless editor with inline placeholder
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Your comment")
                        .font(.system(size: 16))
                        .foregroundStyle(palette.tertiaryText)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $text)
                    .font(.system(size: 16))
                    .foregroundStyle(palette.primaryText)
                    .scrollContentBackground(.hidden)
                    .focused($isEditorFocused)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(errorMessage)
                        .font(.footnote)
                    Spacer()
                }
                .foregroundStyle(.red)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.red.opacity(0.08))
            }

            // Subtle compact HN formatting bar at bottom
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
                if !text.isEmpty {
                    Text("\(text.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.tertiaryText)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(palette.surface.opacity(0.85))
            .overlay(alignment: .top) {
                Rectangle().fill(palette.separator).frame(height: 0.5)
            }
        }
        .background(palette.background)
        .tint(palette.accent)
        #if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(24)
        #endif
            .task {
                switch mode {
                case .reply:
                    if let saved = await env.repository.store.loadDraft(key: draftKey) {
                        text = saved.text
                    }
                case let .edit(item):
                    text = HNHTMLParser.plainText(from: item.text ?? "")
                }
                try? await Task.sleep(for: .milliseconds(180))
                isEditorFocused = true
            }
            .onChange(of: text) { _, _ in
                if !isEditMode { saveDraftIfNeeded() }
            }
    }

    private func parentContext(_ parent: HNItem) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                if let author = parent.author {
                    Text(author)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                if let title = parent.title, !title.isEmpty {
                    Text(HNHTMLParser.decodeEntities(title))
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(3)
                } else if let html = parent.text, !html.isEmpty {
                    Text(HNHTMLParser.plainText(from: html))
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
        }
        .frame(maxHeight: 112)
        .fixedSize(horizontal: false, vertical: true)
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
                env.recordCommentPosted()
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
