import SwiftUI

#if os(iOS)
    import UIKit
#endif

/// Configuration for the Apollo-style anchored comment pull-down menu.
public struct CommentOptionsConfig {
    public let commentID: Int
    public let author: String?
    public let hasParent: Bool
    public let isUpvoted: Bool
    public let isBookmarked: Bool
    public let isOwnComment: Bool
    public let tintColor: Color
    public let shareURL: URL
    public let onUpvote: () -> Void
    public let onToggleSave: () -> Void
    public let onReply: () -> Void
    public let onPeekAncestors: () -> Void
    public let onTapAuthor: (String) -> Void
    public let onSelectText: () -> Void
    public let onCopyText: () -> Void
    public let onCollapseToTop: () -> Void
    public let onEdit: () -> Void
    public let onDelete: () -> Void
    public let onFlag: () -> Void

    public init(
        commentID: Int,
        author: String?,
        hasParent: Bool,
        isUpvoted: Bool,
        isBookmarked: Bool,
        isOwnComment: Bool,
        tintColor: Color,
        shareURL: URL,
        onUpvote: @escaping () -> Void,
        onToggleSave: @escaping () -> Void,
        onReply: @escaping () -> Void,
        onPeekAncestors: @escaping () -> Void,
        onTapAuthor: @escaping (String) -> Void,
        onSelectText: @escaping () -> Void,
        onCopyText: @escaping () -> Void,
        onCollapseToTop: @escaping () -> Void,
        onEdit: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        onFlag: @escaping () -> Void
    ) {
        self.commentID = commentID
        self.author = author
        self.hasParent = hasParent
        self.isUpvoted = isUpvoted
        self.isBookmarked = isBookmarked
        self.isOwnComment = isOwnComment
        self.tintColor = tintColor
        self.shareURL = shareURL
        self.onUpvote = onUpvote
        self.onToggleSave = onToggleSave
        self.onReply = onReply
        self.onPeekAncestors = onPeekAncestors
        self.onTapAuthor = onTapAuthor
        self.onSelectText = onSelectText
        self.onCopyText = onCopyText
        self.onCollapseToTop = onCollapseToTop
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.onFlag = onFlag
    }
}

#if os(iOS)
    /// Zero-scroll-overhead Apollo-style `•••` pull-down menu button backed by a native `UIButton`
    /// with `showsMenuAsPrimaryAction = true`. Menu actions are constructed lazily only on tap
    /// (zero allocation during 120fps `List` scrolling), presenting a sleek Liquid Glass menu
    /// anchored directly to the `•••` button with crisp SF Symbol icons and left-aligned labels.
    public struct CommentOptionsButton: UIViewRepresentable {
        public let config: CommentOptionsConfig

        public init(config: CommentOptionsConfig) {
            self.config = config
        }

        public func makeUIView(context: Context) -> DeferredMenuButton {
            let button = DeferredMenuButton(type: .system)
            let symbolConfig = UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            button.setImage(
                UIImage(systemName: "ellipsis", withConfiguration: symbolConfig),
                for: .normal
            )
            button.showsMenuAsPrimaryAction = true
            // Non-empty seed menu ensures UIKit routes primary tap through contextMenuInteraction.
            button.menu = UIMenu(children: [UIAction(title: "") { _ in }])
            button.accessibilityLabel = "Comment options"
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentHuggingPriority(.required, for: .vertical)
            update(button, with: config)
            return button
        }

        public func updateUIView(_ uiView: DeferredMenuButton, context: Context) {
            update(uiView, with: config)
        }

        private func update(_ button: DeferredMenuButton, with config: CommentOptionsConfig) {
            button.tintColor = UIColor(config.tintColor)
            button.accessibilityIdentifier = "comment-options-\(config.commentID)"
            button.menuProvider = { [weak button] in
                Self.buildMenu(config: config, anchorView: button)
            }
        }

        private static func buildMenu(
            config: CommentOptionsConfig,
            anchorView: UIView?
        ) -> UIMenu {
            var actions: [UIMenuElement] = [
                UIAction(
                    title: config.isUpvoted ? "Remove Upvote" : "Upvote",
                    image: UIImage(systemName: config.isUpvoted ? "arrow.up.circle.fill" : "arrow.up")
                ) { _ in
                    config.onUpvote()
                },
                UIAction(
                    title: config.isBookmarked ? "Unsave" : "Save",
                    image: UIImage(systemName: config.isBookmarked ? "bookmark.slash" : "bookmark")
                ) { _ in
                    config.onToggleSave()
                },
                UIAction(
                    title: "Reply",
                    image: UIImage(systemName: "arrowshape.turn.up.left")
                ) { _ in
                    config.onReply()
                },
            ]

            if config.hasParent {
                actions.append(
                    UIAction(
                        title: "Parent Comment",
                        image: UIImage(systemName: "chevron.up.circle")
                    ) { _ in
                        config.onPeekAncestors()
                    }
                )
            }

            if let author = config.author {
                actions.append(
                    UIAction(
                        title: author,
                        image: UIImage(systemName: "person.circle")
                    ) { _ in
                        config.onTapAuthor(author)
                    }
                )
            }

            actions.append(
                UIAction(
                    title: "Select Text",
                    image: UIImage(systemName: "text.cursor")
                ) { _ in
                    config.onSelectText()
                }
            )

            actions.append(
                UIAction(
                    title: "Copy Text",
                    image: UIImage(systemName: "doc.on.doc")
                ) { _ in
                    config.onCopyText()
                }
            )

            actions.append(
                UIAction(
                    title: "Share",
                    image: UIImage(systemName: "square.and.arrow.up")
                ) { _ in
                    PlatformShare.present(url: config.shareURL, from: anchorView)
                }
            )

            actions.append(
                UIAction(
                    title: "Collapse to Top",
                    image: UIImage(systemName: "arrow.up.to.line")
                ) { _ in
                    config.onCollapseToTop()
                }
            )

            if config.isOwnComment {
                actions.append(
                    UIAction(
                        title: "Edit Comment",
                        image: UIImage(systemName: "pencil")
                    ) { _ in
                        config.onEdit()
                    }
                )
                actions.append(
                    UIAction(
                        title: "Delete Comment",
                        image: UIImage(systemName: "trash"),
                        attributes: .destructive
                    ) { _ in
                        config.onDelete()
                    }
                )
            } else {
                actions.append(
                    UIAction(
                        title: "Flag",
                        image: UIImage(systemName: "flag"),
                        attributes: .destructive
                    ) { _ in
                        config.onFlag()
                    }
                )
            }

            return UIMenu(children: actions)
        }
    }

    public final class DeferredMenuButton: UIButton {
        var menuProvider: (() -> UIMenu)?

        override public func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            configurationForMenuAtLocation location: CGPoint
        ) -> UIContextMenuConfiguration? {
            guard let menuProvider else { return nil }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
                menuProvider()
            }
        }

        override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            bounds.insetBy(dx: -10, dy: -10).contains(point)
        }
    }
#else
    /// macOS fallback using standard SwiftUI `Menu`.
    public struct CommentOptionsButton: View {
        public let config: CommentOptionsConfig

        public init(config: CommentOptionsConfig) {
            self.config = config
        }

        public var body: some View {
            Menu {
                Button(action: config.onUpvote) {
                    Label(config.isUpvoted ? "Remove Upvote" : "Upvote", systemImage: "arrow.up")
                }
                Button(action: config.onToggleSave) {
                    Label(
                        config.isBookmarked ? "Unsave" : "Save",
                        systemImage: config.isBookmarked ? "bookmark.slash" : "bookmark"
                    )
                }
                Button(action: config.onReply) {
                    Label("Reply", systemImage: "arrowshape.turn.up.left")
                }
                if config.hasParent {
                    Button(action: config.onPeekAncestors) {
                        Label("Parent Comment", systemImage: "chevron.up.circle")
                    }
                }
                if let author = config.author {
                    Button { config.onTapAuthor(author) } label: {
                        Label(author, systemImage: "person.circle")
                    }
                }
                Button(action: config.onSelectText) {
                    Label("Select Text", systemImage: "text.cursor")
                }
                Button(action: config.onCopyText) {
                    Label("Copy Text", systemImage: "doc.on.doc")
                }
                ShareLink(item: config.shareURL) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                Button(action: config.onCollapseToTop) {
                    Label("Collapse to Top", systemImage: "arrow.up.to.line")
                }
                if config.isOwnComment {
                    Button(action: config.onEdit) {
                        Label("Edit Comment", systemImage: "pencil")
                    }
                    Button(role: .destructive, action: config.onDelete) {
                        Label("Delete Comment", systemImage: "trash")
                    }
                } else {
                    Button(role: .destructive, action: config.onFlag) {
                        Label("Flag", systemImage: "flag")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(config.tintColor)
                    .frame(width: 28, height: 22)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Comment options")
        }
    }
#endif
