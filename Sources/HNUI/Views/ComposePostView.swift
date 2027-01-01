import HNCore
import SwiftUI

/// Clean story composer for submitting links, Ask HN, or Show HN posts with auto-saved drafts.
public struct ComposePostView: View {
    public enum PostKind: String, CaseIterable, Identifiable {
        case link = "Link"
        case text = "Text / Ask"

        public var id: String { rawValue }
    }

    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var postKind: PostKind = .link
    @State private var title = ""
    @State private var urlString = ""
    @State private var bodyText = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    public let onSubmitted: () -> Void

    private static let draftKey = "story"

    public init(onSubmitted: @escaping () -> Void = {}) {
        self.onSubmitted = onSubmitted
    }

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var canSubmit: Bool {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, cleanTitle.count <= 80, !isSubmitting else { return false }
        switch postKind {
        case .link:
            return !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .text:
            return !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $postKind) {
                        ForEach(PostKind.allCases) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }

                Section {
                    TextField("Title", text: $title, axis: .vertical)
                        .lineLimit(1 ... 3)
                    HStack {
                        Text("Keep titles concise and factual.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(title.count)/80")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(title.count > 80 ? .red : .secondary)
                    }
                } header: {
                    Text("Headline")
                }

                if postKind == .link {
                    Section {
                        TextField("https://example.com/article", text: $urlString)
                        #if os(iOS)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                        #endif
                            .autocorrectionDisabled()
                    } header: {
                        Text("URL")
                    } footer: {
                        Text(
                            "Submit either a URL or body text. For Show HN, prefix your title with \"Show HN:\"."
                        )
                    }
                } else {
                    Section {
                        TextEditor(text: $bodyText)
                            .frame(minHeight: 160)
                    } header: {
                        Text("Text")
                    } footer: {
                        Text("For questions to the community, prefix your title with \"Ask HN:\".")
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.callout)
                    }
                }
            }
            .navigationTitle("New Post")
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
                            Button("Post") {
                                Task { await submit() }
                            }
                            .fontWeight(.semibold)
                            .disabled(!canSubmit)
                        }
                    }
                }
                .task {
                    if let saved = await env.repository.store.loadDraft(key: Self.draftKey) {
                        title = saved.title
                        urlString = saved.url
                        bodyText = saved.text
                        if !saved.text.isEmpty, saved.url.isEmpty {
                            postKind = .text
                        }
                    }
                }
                .onChange(of: title) { _, _ in saveDraftIfNeeded() }
                .onChange(of: urlString) { _, _ in saveDraftIfNeeded() }
                .onChange(of: bodyText) { _, _ in saveDraftIfNeeded() }
        }
        .tint(palette.accent)
    }

    private func saveDraftIfNeeded() {
        let hasContent = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let draft = SQLiteStore.Draft(key: Self.draftKey, title: title, url: urlString, text: bodyText)
        Task {
            if hasContent {
                try? await env.repository.store.saveDraft(draft)
            } else {
                try? await env.repository.store.deleteDraft(key: Self.draftKey)
            }
            await env.refreshDrafts()
        }
    }

    private func submit() async {
        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            _ = try await env.repository.submitStory(
                title: title,
                urlString: postKind == .link ? urlString : nil,
                text: postKind == .text ? bodyText : nil
            )
            env.recordStorySubmitted()
            try? await env.repository.store.deleteDraft(key: Self.draftKey)
            await env.refreshDrafts()
            PlatformHaptics.success(enabled: env.settings.hapticsEnabled)
            env.showToast("Submitted to Hacker News", systemImage: "paperplane.fill", style: .success)
            onSubmitted()
            dismiss()
        } catch {
            PlatformHaptics.error(enabled: env.settings.hapticsEnabled)
            errorMessage = error.localizedDescription
        }
    }
}
