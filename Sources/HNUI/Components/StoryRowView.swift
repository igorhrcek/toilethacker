import HNCore
import SwiftUI

/// Calm, crisp, editorial story row designed for zero clutter, isolated borderless buttons inside `List`,
/// and unmistakable Small vs Large site icon rendering.
public struct StoryRowView: View {
    public let item: HNItem
    public let rank: Int?
    public let isRead: Bool
    public let isUpvoted: Bool
    public let isBookmarked: Bool
    public let siteIconStyle: AppSettings.SiteIconStyle
    public let siteIconColorMode: AppSettings.SiteIconColorMode
    public let layoutStyle: AppSettings.StoryLayoutStyle
    public let showRankNumber: Bool
    public let cleanPrefixes: Bool
    public let tintMetadataAccent: Bool
    public let palette: ThemePalette
    public let typography: ThemeTypography
    public let onTapStory: () -> Void
    public let onTapComments: () -> Void

    public init(
        item: HNItem,
        rank: Int? = nil,
        isRead: Bool,
        isUpvoted: Bool,
        isBookmarked: Bool,
        siteIconStyle: AppSettings.SiteIconStyle = .small,
        siteIconColorMode: AppSettings.SiteIconColorMode = .fullColor,
        layoutStyle: AppSettings.StoryLayoutStyle = .standard,
        showRankNumber: Bool = false,
        cleanPrefixes: Bool = false,
        tintMetadataAccent: Bool = false,
        palette: ThemePalette,
        typography: ThemeTypography,
        onTapStory: @escaping () -> Void,
        onTapComments: @escaping () -> Void
    ) {
        self.item = item
        self.rank = rank
        self.isRead = isRead
        self.isUpvoted = isUpvoted
        self.isBookmarked = isBookmarked
        self.siteIconStyle = siteIconStyle
        self.siteIconColorMode = siteIconColorMode
        self.layoutStyle = layoutStyle
        self.showRankNumber = showRankNumber
        self.cleanPrefixes = cleanPrefixes
        self.tintMetadataAccent = tintMetadataAccent
        self.palette = palette
        self.typography = typography
        self.onTapStory = onTapStory
        self.onTapComments = onTapComments
    }

    public static func parseTitle(_ raw: String, cleanPrefixes: Bool) -> (badge: String?, headline: String) {
        guard cleanPrefixes else { return (nil, raw) }
        for (prefix, tag) in [("Show HN: ", "Show"), ("Ask HN: ", "Ask"), ("Tell HN: ", "Tell")]
            where raw.hasPrefix(prefix)
        {
            return (tag, String(raw.dropFirst(prefix.count)))
        }
        return (nil, raw)
    }

    private var parsedTitle: (badge: String?, headline: String) {
        Self.parseTitle(item.cleanTitle, cleanPrefixes: cleanPrefixes)
    }

    public var body: some View {
        let titleInfo = parsedTitle
        let isCompact = layoutStyle == .compact

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                if showRankNumber, let rank {
                    Text("\(rank)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.tertiaryText)
                        .frame(minWidth: 20, alignment: .trailing)
                }

                // Left content column: unmistakable Large favicon or inline Small favicon
                Button(action: onTapStory) {
                    HStack(alignment: .top, spacing: 10) {
                        if !isCompact, siteIconStyle == .large, let host = item.rootHost {
                            FaviconView(
                                host: host,
                                palette: palette,
                                style: .large,
                                colorMode: siteIconColorMode
                            )
                            .padding(.top, 2)
                        }

                        VStack(alignment: .leading, spacing: isCompact ? 3.5 : 5) {
                            HStack(spacing: 5) {
                                if let badge = titleInfo.badge {
                                    Text(badge)
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 5.5)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(palette.accent.opacity(0.14)))
                                }

                                if let domain = item.displayDomain {
                                    if !isCompact, siteIconStyle == .small, let host = item.rootHost {
                                        FaviconView(
                                            host: host,
                                            palette: palette,
                                            style: .small,
                                            colorMode: siteIconColorMode
                                        )
                                    }
                                    Text(domain)
                                        .font(typography.metadata)
                                        .foregroundStyle(
                                            tintMetadataAccent ? palette.accent : palette
                                                .secondaryText
                                        )
                                        .lineLimit(1)
                                } else if item.kind == .job {
                                    Text("YC Job")
                                        .font(typography.metadataBold)
                                        .foregroundStyle(palette.accent)
                                } else if titleInfo.badge == nil {
                                    Text("Hacker News")
                                        .font(typography.metadata)
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }

                            Text(titleInfo.headline)
                                .font(typography.storyTitle)
                                .foregroundStyle(isRead ? palette.secondaryText : palette.primaryText)
                                .lineSpacing(isCompact ? 1 : 2)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 10) {
                                HStack(spacing: 3) {
                                    Image(systemName: isUpvoted ? "arrow.up.circle.fill" : "arrow.up")
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text("\(item.score + (isUpvoted ? 1 : 0))")
                                        .monospacedDigit()
                                }
                                .foregroundStyle(isUpvoted ? palette.upvote : palette.secondaryText)

                                if !isCompact, let author = item.author {
                                    HStack(spacing: 3) {
                                        Image(systemName: "person")
                                            .font(.system(size: 10, weight: .medium))
                                        Text(author)
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(
                                        tintMetadataAccent ? palette.accent.opacity(0.9) : palette
                                            .secondaryText
                                    )
                                }

                                HStack(spacing: 3) {
                                    Image(systemName: "clock")
                                        .font(.system(size: 10, weight: .medium))
                                    Text(item.relativeAge())
                                        .monospacedDigit()
                                }
                                .foregroundStyle(palette.tertiaryText)

                                if isBookmarked {
                                    Image(systemName: "bookmark.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(palette.accent)
                                }
                            }
                            .font(typography.metadata)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("story-primary-\(item.id)")

                // Right comment pill: always 1-tap to discussion
                if item.kind != .job {
                    Button(action: onTapComments) {
                        VStack(spacing: 2) {
                            Image(systemName: "bubble.right")
                                .font(.system(size: 12, weight: .medium))
                            Text("\(item.descendants)")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(item.descendants > 0 ? palette.secondaryText : palette.tertiaryText)
                        .frame(width: 44, height: isCompact ? 38 : 46)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.surface)
                        )
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(item.descendants) comments")
                }
            }

            if layoutStyle == .full, let articleURL = item.url {
                Button(action: onTapStory) {
                    ArticlePreviewImageView(
                        articleURL: articleURL,
                        height: 168,
                        cornerRadius: 12,
                        palette: palette
                    )
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(
            .vertical,
            isCompact ? max(6, typography.rowVerticalPadding - 4) : typography.rowVerticalPadding
        )
        .padding(.horizontal, 16)
        .background(palette.background)
    }
}
