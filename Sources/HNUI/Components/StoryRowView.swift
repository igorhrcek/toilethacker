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
    public let showPreviewPlaceholderImage: Bool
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
        showPreviewPlaceholderImage: Bool = false,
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
        self.showPreviewPlaceholderImage = showPreviewPlaceholderImage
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

        Group {
            if layoutStyle == .full {
                fullStoryLayout(titleInfo: titleInfo)
            } else {
                compactOrStandardLayout(titleInfo: titleInfo, isCompact: isCompact)
            }
        }
        .padding(
            .vertical,
            isCompact ? max(6, typography.rowVerticalPadding - 4) : typography.rowVerticalPadding
        )
        .padding(.horizontal, 16)
        .background(palette.background)
    }

    // MARK: - Full Story Style Layout (Site -> Image -> Title -> Metadata)

    private func fullStoryLayout(titleInfo: (badge: String?, headline: String)) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1) Site name / domain row (with rank & favicon if enabled)
            Button(action: onTapStory) {
                HStack(alignment: .center, spacing: siteIconStyle == .large ? 8 : 6) {
                    if showRankNumber, let rank {
                        Text("\(rank)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.tertiaryText)
                            .frame(minWidth: 18, alignment: .trailing)
                    }

                    if siteIconStyle != .off, let host = item.rootHost {
                        FaviconView(
                            host: host,
                            palette: palette,
                            style: siteIconStyle,
                            colorMode: siteIconColorMode
                        )
                    }

                    if let domain = item.displayDomain {
                        Text(domain)
                            .font(typography.metadata)
                            .foregroundStyle(
                                tintMetadataAccent ? palette.accent : palette.secondaryText
                            )
                            .lineLimit(1)
                    } else if item.kind == .job {
                        Text("YC Job")
                            .font(typography.metadataBold)
                            .foregroundStyle(palette.accent)
                    } else {
                        Text("Hacker News")
                            .font(typography.metadata)
                            .foregroundStyle(palette.secondaryText)
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)

            // 2) Featured article preview image (between site name and title)
            if showPreviewPlaceholderImage {
                Button(action: onTapStory) {
                    samplePreviewHero
                        .padding(.top, 8)
                        .padding(.bottom, 2)
                }
                .buttonStyle(.borderless)
            } else if let articleURL = item.url {
                ArticlePreviewImageView(
                    articleURL: articleURL,
                    height: 172,
                    cornerRadius: 12,
                    topPadding: 8,
                    bottomPadding: 2,
                    palette: palette,
                    onTap: onTapStory
                )
            }

            // 3) Story title (and Ask/Show/Tell badge if enabled)
            Button(action: onTapStory) {
                VStack(alignment: .leading, spacing: 5) {
                    if let badge = titleInfo.badge {
                        prefixBadge(badge)
                    }

                    Text(titleInfo.headline)
                        .font(typography.storyTitle)
                        .foregroundStyle(isRead ? palette.secondaryText : palette.primaryText)
                        .lineSpacing(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("story-primary-\(item.id)")

            // 4) Metadata row (points, author, age, bookmark, and comments pill)
            HStack(alignment: .center, spacing: 10) {
                Button(action: onTapStory) {
                    metadataRow(isCompact: false, titleInfo: titleInfo)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)

                if item.kind != .job {
                    commentButton(compact: true)
                }
            }
            .padding(.top, 8)
        }
    }

    // MARK: - Compact & Standard Layouts

    private func compactOrStandardLayout(
        titleInfo: (badge: String?, headline: String),
        isCompact: Bool
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if showRankNumber, let rank {
                Text("\(rank)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.tertiaryText)
                    .frame(minWidth: 20, alignment: .trailing)
            }

            // Left content column: Compact keeps site icons while hiding the top domain bar and author
            Button(action: onTapStory) {
                HStack(alignment: isCompact ? .center : .top, spacing: 10) {
                    if siteIconStyle == .large, let host = item.rootHost {
                        FaviconView(
                            host: host,
                            palette: palette,
                            style: .large,
                            colorMode: siteIconColorMode
                        )
                        .padding(.top, isCompact ? 0 : 2)
                    }

                    VStack(alignment: .leading, spacing: isCompact ? 4 : 5) {
                        if !isCompact {
                            HStack(spacing: 5) {
                                if let badge = titleInfo.badge {
                                    prefixBadge(badge)
                                }

                                if let domain = item.displayDomain {
                                    if siteIconStyle == .small, let host = item.rootHost {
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
                        }

                        Text(titleInfo.headline)
                            .font(typography.storyTitle)
                            .foregroundStyle(isRead ? palette.secondaryText : palette.primaryText)
                            .lineSpacing(isCompact ? 1 : 2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)

                        metadataRow(isCompact: isCompact, titleInfo: titleInfo)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("story-primary-\(item.id)")

            // Right comment pill: always 1-tap to discussion
            if item.kind != .job {
                commentButton(compact: isCompact)
            }
        }
    }

    // MARK: - Shared Subviews

    private func metadataRow(
        isCompact: Bool,
        titleInfo: (badge: String?, headline: String)
    ) -> some View {
        HStack(spacing: isCompact ? 8 : 10) {
            if isCompact, let badge = titleInfo.badge {
                prefixBadge(badge)
            }

            if isCompact, let domain = item.displayDomain {
                HStack(spacing: 4) {
                    if siteIconStyle == .small, let host = item.rootHost {
                        FaviconView(
                            host: host,
                            palette: palette,
                            style: .small,
                            colorMode: siteIconColorMode
                        )
                    }
                    Text(domain)
                        .foregroundStyle(
                            tintMetadataAccent ? palette.accent : palette.tertiaryText
                        )
                        .lineLimit(1)
                }
            } else if isCompact, item.kind == .job {
                Text("YC Job")
                    .fontWeight(.semibold)
                    .foregroundStyle(palette.accent)
            }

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

    private func commentButton(compact: Bool) -> some View {
        Button(action: onTapComments) {
            if compact {
                HStack(spacing: 3.5) {
                    Image(systemName: "bubble.right")
                        .font(.system(size: 11, weight: .medium))
                    Text("\(item.descendants)")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(
                    item.descendants > 0 ? palette.secondaryText : palette.tertiaryText
                )
                .padding(.horizontal, 8)
                .frame(minWidth: 46, minHeight: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(palette.surface)
                )
            } else {
                VStack(spacing: 2) {
                    Image(systemName: "bubble.right")
                        .font(.system(size: 12, weight: .medium))
                    Text("\(item.descendants)")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(
                    item.descendants > 0 ? palette.secondaryText : palette.tertiaryText
                )
                .frame(width: 44, height: 46)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.surface)
                )
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("\(item.descendants) comments")
    }

    private func prefixBadge(_ badge: String) -> some View {
        Text(badge)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(palette.accent)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(palette.accent.opacity(0.14)))
    }

    private var samplePreviewHero: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [
                    palette.accent.opacity(palette.isDark ? 0.34 : 0.24),
                    palette.elevatedSurface,
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Featured Article Image")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(palette.accent)

                Text(item.displayDomain ?? "article preview")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 116)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 0.5)
        }
    }
}
