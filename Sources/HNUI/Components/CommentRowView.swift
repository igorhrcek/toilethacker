import HNCore
import SwiftUI

/// Ultra-lightweight flat comment cell optimized for 120fps `List` scrolling.
/// Uses a single crisp vertical rail, staircase indentation, per-comment hairline divider,
/// and a lazy UIKit `•••` pull-down menu anchored directly to the button (Apollo-style).
public struct CommentRowView: View {
    public let row: FlatCommentRow
    public let isCollapsed: Bool
    public let isUpvoted: Bool
    public let isBookmarked: Bool
    public let isOwnComment: Bool
    public let railStyle: AppSettings.ThreadRailStyle
    public let newCommentHighlightStyle: AppSettings.NewCommentHighlightStyle
    public let tintMetadataAccent: Bool
    public let dimFlagged: Bool
    public let highlightQuery: String?
    public let palette: ThemePalette
    public let typography: ThemeTypography
    public let onTapCollapse: () -> Void
    public let onOpenURL: (URL) -> Void
    public let onTapAuthor: (String) -> Void
    public let onReply: () -> Void
    public let onUpvote: () -> Void
    public let onToggleSave: () -> Void
    public let onPeekAncestors: () -> Void
    public let onSelectText: () -> Void
    public let onCopyText: (() -> Void)?
    public let onCollapseToTop: () -> Void
    public let onEdit: () -> Void
    public let onDelete: () -> Void
    public let onFlag: () -> Void

    private var cappedDepth: Int {
        min(row.depth, 6)
    }

    private var indentWidth: CGFloat {
        CGFloat(cappedDepth) * typography.commentIndentStep
    }

    public init(
        row: FlatCommentRow,
        isCollapsed: Bool,
        isUpvoted: Bool,
        isBookmarked: Bool,
        isOwnComment: Bool,
        railStyle: AppSettings.ThreadRailStyle = .multiColor,
        newCommentHighlightStyle: AppSettings.NewCommentHighlightStyle = .tinted,
        tintMetadataAccent: Bool = false,
        dimFlagged: Bool = true,
        highlightQuery: String?,
        palette: ThemePalette,
        typography: ThemeTypography,
        onTapCollapse: @escaping () -> Void,
        onOpenURL: @escaping (URL) -> Void,
        onTapAuthor: @escaping (String) -> Void,
        onReply: @escaping () -> Void,
        onUpvote: @escaping () -> Void,
        onToggleSave: @escaping () -> Void,
        onPeekAncestors: @escaping () -> Void,
        onSelectText: @escaping () -> Void,
        onCopyText: (() -> Void)? = nil,
        onCollapseToTop: @escaping () -> Void,
        onEdit: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        onFlag: @escaping () -> Void
    ) {
        self.row = row
        self.isCollapsed = isCollapsed
        self.isUpvoted = isUpvoted
        self.isBookmarked = isBookmarked
        self.isOwnComment = isOwnComment
        self.railStyle = railStyle
        self.newCommentHighlightStyle = newCommentHighlightStyle
        self.tintMetadataAccent = tintMetadataAccent
        self.dimFlagged = dimFlagged
        self.highlightQuery = highlightQuery
        self.palette = palette
        self.typography = typography
        self.onTapCollapse = onTapCollapse
        self.onOpenURL = onOpenURL
        self.onTapAuthor = onTapAuthor
        self.onReply = onReply
        self.onUpvote = onUpvote
        self.onToggleSave = onToggleSave
        self.onPeekAncestors = onPeekAncestors
        self.onSelectText = onSelectText
        self.onCopyText = onCopyText
        self.onCollapseToTop = onCollapseToTop
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.onFlag = onFlag
    }

    public var body: some View {
        let verticalPad = isCollapsed
            ? min(typography.commentVerticalPadding, 13)
            : typography.commentVerticalPadding

        HStack(alignment: .top, spacing: 10) {
            if cappedDepth > 0, railStyle != .off {
                RoundedRectangle(cornerRadius: 0.75, style: .continuous)
                    .fill(palette.depthGuideColor(for: row.depth, style: railStyle))
                    .frame(width: 1.5)
                    .padding(.vertical, 2)
            }

            VStack(alignment: .leading, spacing: isCollapsed ? 0 : 7) {
                HStack(spacing: 6) {
                    if let author = row.item.author {
                        Button {
                            onTapAuthor(author)
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "person")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(
                                        (row.isOP || tintMetadataAccent)
                                            ? palette.accent.opacity(0.85)
                                            : palette.tertiaryText
                                    )
                                Text(author)
                                    .font(typography.metadataBold)
                                    .foregroundStyle(
                                        (row.isOP || tintMetadataAccent)
                                            ? palette.accent
                                            : palette.primaryText
                                    )
                            }
                        }
                        .buttonStyle(.borderless)
                    } else {
                        Text("[deleted]")
                            .font(typography.metadata)
                            .foregroundStyle(palette.tertiaryText)
                    }

                    if row.isOP {
                        Text("OP")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(palette.accent.opacity(0.14)))
                    }

                    if isOwnComment {
                        Text("YOU")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(palette.elevatedSurface))
                    }

                    if row.isNewSinceLastVisit, newCommentHighlightStyle != .off {
                        Text("NEW")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(palette.accent.opacity(0.16)))
                            .accessibilityLabel("New comment")
                    }

                    if isUpvoted {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.upvote)
                    }

                    if isBookmarked {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(palette.accent)
                    }

                    Spacer(minLength: 4)

                    if isCollapsed {
                        let hiddenCount = row.descendantCount + 1
                        HStack(spacing: 6) {
                            Text("\(hiddenCount)")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 1.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(palette.accent.opacity(0.16))
                                )
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.tertiaryText)
                        }
                    } else {
                        CommentOptionsButton(
                            config: CommentOptionsConfig(
                                commentID: row.id,
                                author: row.item.author,
                                hasParent: row.depth > 0,
                                isUpvoted: isUpvoted,
                                isBookmarked: isBookmarked,
                                isOwnComment: isOwnComment,
                                tintColor: palette.tertiaryText,
                                shareURL: row.item.hnURL,
                                onUpvote: onUpvote,
                                onToggleSave: onToggleSave,
                                onReply: onReply,
                                onPeekAncestors: onPeekAncestors,
                                onTapAuthor: onTapAuthor,
                                onSelectText: onSelectText,
                                onCopyText: {
                                    if let onCopyText {
                                        onCopyText()
                                    } else {
                                        PlatformClipboard.copy(
                                            HNHTMLParser.plainText(from: row.item.text ?? "")
                                        )
                                    }
                                },
                                onCollapseToTop: onCollapseToTop,
                                onEdit: onEdit,
                                onDelete: onDelete,
                                onFlag: onFlag
                            )
                        )
                        .frame(width: 24, height: 16)

                        HStack(spacing: 3) {
                            Image(systemName: "clock")
                                .font(.system(size: 10, weight: .medium))
                            Text(row.item.relativeAge())
                                .monospacedDigit()
                        }
                        .font(typography.metadata)
                        .foregroundStyle(palette.tertiaryText)
                    }
                }
                .frame(height: 20)
                .transaction { $0.animation = nil }

                if !isCollapsed {
                    RichTextView(
                        blocks: row.blocks,
                        palette: palette,
                        typography: typography,
                        highlightQuery: highlightQuery,
                        onOpenURL: onOpenURL
                    )
                    .transition(.identity)
                    .transaction { $0.animation = nil }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.vertical, verticalPad)
        .padding(.leading, 16 + indentWidth)
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .opacity((dimFlagged && (row.item.isDead || row.item.isDeleted)) ? 0.45 : 1.0)
        .background(rowBackground)
        .overlay(alignment: .leading) {
            if row.isNewSinceLastVisit, newCommentHighlightStyle == .tinted {
                Rectangle()
                    .fill(palette.accent.opacity(0.85))
                    .frame(width: 2.5)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.separator)
                .frame(height: 0.5)
                .padding(.leading, row.depth == 0 ? 0 : 16 + indentWidth)
        }
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture {
            onTapCollapse()
        }
        .contextMenu {
            Button(action: onUpvote) {
                Label(isUpvoted ? "Remove Upvote" : "Upvote", systemImage: "arrow.up")
            }
            Button(action: onToggleSave) {
                Label(
                    isBookmarked ? "Unsave" : "Save",
                    systemImage: isBookmarked ? "bookmark.slash" : "bookmark"
                )
            }
            Button(action: onReply) {
                Label("Reply", systemImage: "arrowshape.turn.up.left")
            }
            Divider()
            if row.depth > 0 {
                Button(action: onPeekAncestors) {
                    Label("Parent Comment", systemImage: "chevron.up.circle")
                }
            }
            if let author = row.item.author {
                Button { onTapAuthor(author) } label: {
                    Label(author, systemImage: "person.circle")
                }
            }
            Button(action: onSelectText) {
                Label("Select Text", systemImage: "text.cursor")
            }
            Button {
                if let onCopyText {
                    onCopyText()
                } else {
                    PlatformClipboard.copy(HNHTMLParser.plainText(from: row.item.text ?? ""))
                }
            } label: {
                Label("Copy Text", systemImage: "doc.on.doc")
            }
            ShareLink(item: row.item.hnURL) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Divider()
            Button(action: onCollapseToTop) {
                Label("Collapse to Top", systemImage: "arrow.up.to.line")
            }
            if isOwnComment {
                Button(action: onEdit) {
                    Label("Edit Comment", systemImage: "pencil")
                }
                Button(role: .destructive, action: onDelete) {
                    Label("Delete Comment", systemImage: "trash")
                }
            } else {
                Button(role: .destructive, action: onFlag) {
                    Label("Flag", systemImage: "flag")
                }
            }
        }
    }

    private var rowBackground: some View {
        ZStack {
            palette.background
            if row.isNewSinceLastVisit, newCommentHighlightStyle == .tinted {
                palette.accent.opacity(palette.isDark ? 0.085 : 0.055)
            }
        }
    }
}
