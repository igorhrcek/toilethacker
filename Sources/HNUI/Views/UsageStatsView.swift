import HNCore
import SwiftUI

/// Presentation and formatting helpers for `UsageStats` views.
public enum UsageStatsPresentation {
    public struct ActivityTile: Identifiable, Sendable, Equatable {
        public let id: String
        public let title: String
        public let value: String
        public let subtitle: String?
        public let systemImage: String
        public let isActive: Bool
    }

    public static func comparisonUnitTitle(_ comparison: UsageStats.DistanceComparison) -> String {
        if comparison.formattedCount == "1.0" || abs(comparison.count - 1.0) < 0.05 {
            return comparison.singularTitle
        }
        return comparison.title
    }

    public static func primaryComparisonCaption(for stats: UsageStats) -> String {
        guard stats.scrolledMeters >= 0.01 else {
            return "Scroll feeds and threads to log distance"
        }
        let primary = stats.primaryDistanceComparison
        return "Equivalent to \(primary.formattedCount) \(comparisonUnitTitle(primary))"
    }

    public static func nextRankLabel(for stats: UsageStats) -> String {
        guard let next = stats.nextRank else {
            return "Top rank unlocked"
        }
        let remaining = max(0, next.minXP - stats.xp)
        return "Next: \(next.title) (\(remaining.formatted()) XP left)"
    }

    public static func comparisonUnitSize(
        _ comparison: UsageStats.DistanceComparison,
        usesMetric: Bool
    ) -> String {
        let meters = comparison.unitMeters
        if usesMetric {
            if meters < 1.0 {
                return String(format: "%.2f m each", meters)
            }
            if meters < 1000.0 {
                if meters.truncatingRemainder(dividingBy: 1) == 0 {
                    return String(format: "%.0f m each", meters)
                }
                return String(format: "%.1f m each", meters)
            }
            return String(format: "%.1f km each", meters / 1000.0)
        } else {
            let feet = meters / 0.3048
            if feet < 1.0 {
                let inches = meters / 0.0254
                return String(format: "%.1f in each", inches)
            }
            if feet < 5280.0 {
                return "\(Int(feet.rounded())) ft each"
            }
            return String(format: "%.1f mi each", meters / 1609.344)
        }
    }

    public static func activityTiles(for stats: UsageStats) -> [ActivityTile] {
        let skippedSubtitle = stats.commentsSkippedByCollapse > 0
            ? "\(stats.commentsSkippedByCollapse.formatted()) replies skipped"
            : nil
        let lateNightSubtitle = stats.lateNightSessions > 0
            ? "\(stats.lateNightSessions.formatted()) late-night"
            : nil
        let depthUnit = stats.deepestThreadDepth == 1 ? "level" : "levels"
        let commentUnit = stats.largestThreadComments == 1 ? "comment" : "comments"

        return [
            ActivityTile(
                id: "stories_read",
                title: "Stories Read",
                value: stats.storiesRead.formatted(),
                subtitle: nil,
                systemImage: "book.closed.fill",
                isActive: stats.storiesRead > 0
            ),
            ActivityTile(
                id: "articles_opened",
                title: "Articles Opened",
                value: stats.articlesOpened.formatted(),
                subtitle: nil,
                systemImage: "safari.fill",
                isActive: stats.articlesOpened > 0
            ),
            ActivityTile(
                id: "threads_opened",
                title: "Threads Opened",
                value: stats.threadsOpened.formatted(),
                subtitle: nil,
                systemImage: "bubble.left.and.bubble.right.fill",
                isActive: stats.threadsOpened > 0
            ),
            ActivityTile(
                id: "comments_collapsed",
                title: "Comments Collapsed",
                value: stats.commentsCollapsed.formatted(),
                subtitle: skippedSubtitle,
                systemImage: "arrow.down.right.and.arrow.up.left",
                isActive: stats.commentsCollapsed > 0
            ),
            ActivityTile(
                id: "upvotes_given",
                title: "Upvotes Given",
                value: stats.upvotesGiven.formatted(),
                subtitle: nil,
                systemImage: "arrow.up.circle.fill",
                isActive: stats.upvotesGiven > 0
            ),
            ActivityTile(
                id: "comments_posted",
                title: "Comments Posted",
                value: stats.commentsPosted.formatted(),
                subtitle: nil,
                systemImage: "text.bubble.fill",
                isActive: stats.commentsPosted > 0
            ),
            ActivityTile(
                id: "stories_submitted",
                title: "Stories Submitted",
                value: stats.storiesSubmitted.formatted(),
                subtitle: nil,
                systemImage: "square.and.pencil",
                isActive: stats.storiesSubmitted > 0
            ),
            ActivityTile(
                id: "bookmarks_saved",
                title: "Bookmarks Saved",
                value: stats.bookmarksSaved.formatted(),
                subtitle: nil,
                systemImage: "bookmark.fill",
                isActive: stats.bookmarksSaved > 0
            ),
            ActivityTile(
                id: "searches_run",
                title: "Searches Run",
                value: stats.searchesRun.formatted(),
                subtitle: nil,
                systemImage: "magnifyingglass",
                isActive: stats.searchesRun > 0
            ),
            ActivityTile(
                id: "deepest_thread",
                title: "Deepest Thread",
                value: "\(stats.deepestThreadDepth) \(depthUnit)",
                subtitle: nil,
                systemImage: "arrow.triangle.branch",
                isActive: stats.deepestThreadDepth > 0
            ),
            ActivityTile(
                id: "biggest_thread",
                title: "Biggest Thread",
                value: "\(stats.largestThreadComments.formatted()) \(commentUnit)",
                subtitle: nil,
                systemImage: "text.alignleft",
                isActive: stats.largestThreadComments > 0
            ),
            ActivityTile(
                id: "sessions",
                title: "Sessions",
                value: stats.sessionsCount.formatted(),
                subtitle: lateNightSubtitle,
                systemImage: "clock.fill",
                isActive: stats.sessionsCount > 0
            ),
            ActivityTile(
                id: "feed_refreshes",
                title: "Feed Refreshes",
                value: stats.feedRefreshes.formatted(),
                subtitle: nil,
                systemImage: "arrow.clockwise",
                isActive: stats.feedRefreshes > 0
            ),
            ActivityTile(
                id: "stories_hidden",
                title: "Stories Hidden",
                value: stats.storiesHidden.formatted(),
                subtitle: nil,
                systemImage: "eye.slash.fill",
                isActive: stats.storiesHidden > 0
            ),
        ]
    }
}

/// Compact, tappable Reading Stats summary card embedded in `UserProfileView`.
public struct UsageStatsSummaryCard: View {
    public let stats: UsageStats
    public let palette: ThemePalette
    public let usesMetric: Bool
    public let showsQuickPills: Bool

    public init(
        stats: UsageStats,
        palette: ThemePalette,
        usesMetric: Bool = Locale.current.measurementSystem == .metric,
        showsQuickPills: Bool = true
    ) {
        self.stats = stats
        self.palette = palette
        self.usesMetric = usesMetric
        self.showsQuickPills = showsQuickPills
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.accent.opacity(0.15))
                        .frame(width: 40, height: 40)
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(palette.accent.opacity(0.28), lineWidth: 1)
                        .frame(width: 40, height: 40)
                    Image(systemName: stats.currentRank.systemImage)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(stats.currentRank.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                    Text("\(stats.xp.formatted()) XP")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .monospacedDigit()
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(stats.formattedDistance(usesMetric: usesMetric))
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.primaryText)
                        .monospacedDigit()
                    Text("scrolled")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.tertiaryText)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: stats.primaryDistanceComparison.systemImage)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Text(UsageStatsPresentation.primaryComparisonCaption(for: stats))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
            }

            VStack(alignment: .leading, spacing: 5) {
                StatsProgressBar(
                    progress: stats.rankProgress,
                    trackColor: palette.elevatedSurface,
                    fillColor: palette.accent,
                    height: 5
                )

                Text(UsageStatsPresentation.nextRankLabel(for: stats))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.tertiaryText)
                    .monospacedDigit()
                    .lineLimit(1)
            }

            if showsQuickPills {
                HStack(spacing: 8) {
                    summaryPill(
                        icon: "flame.fill",
                        text: "\(stats.effectiveCurrentStreak())d streak"
                    )
                    summaryPill(
                        icon: "book.closed.fill",
                        text: "\(stats.storiesRead.formatted()) read"
                    )
                    summaryPill(
                        icon: "trophy.fill",
                        text: "\(stats.unlockedAchievementCount)/\(stats.achievements.count)"
                    )
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func summaryPill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(palette.accent)
            Text(text)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.primaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(palette.elevatedSurface)
        )
    }
}

/// Compact 2x2 quick-stat teaser grid displayed in the signed-out Profile tab.
struct UsageStatsQuickTeaserGrid: View {
    let stats: UsageStats
    let palette: ThemePalette
    let usesMetric: Bool

    init(
        stats: UsageStats,
        palette: ThemePalette,
        usesMetric: Bool = Locale.current.measurementSystem == .metric
    ) {
        self.stats = stats
        self.palette = palette
        self.usesMetric = usesMetric
    }

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            teaserCell(
                title: "Scroll Distance",
                value: stats.formattedDistance(usesMetric: usesMetric),
                icon: "arrow.up.and.down.text.horizontal"
            )
            teaserCell(
                title: "Stories Read",
                value: stats.storiesRead.formatted(),
                icon: "book.closed.fill"
            )
            teaserCell(
                title: "Streak",
                value: "\(stats.effectiveCurrentStreak())d",
                icon: "flame.fill"
            )
            teaserCell(
                title: "Badges",
                value: "\(stats.unlockedAchievementCount)/\(stats.achievements.count)",
                icon: "trophy.fill"
            )
        }
    }

    private func teaserCell(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            }
            Text(value)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundStyle(palette.primaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(palette.elevatedSurface)
        )
    }
}

/// Full push-navigated Gamified Usage Stats dashboard.
public struct UsageStatsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var unitToggleNamespace

    @State private var usesMetric = Locale.current.measurementSystem == .metric
    @State private var isShowingResetConfirmation = false
    @State private var isShowingRankLadder = false

    public init() {}

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    private var typography: ThemeTypography {
        ThemeTypography(settings: env.settings)
    }

    private var stats: UsageStats {
        env.usageStats
    }

    private let twoColumnGrid = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                heroCard
                distanceEquivalentsSection
                activityBentoSection
                achievementsSection
                footerSection
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(palette.background)
        .navigationTitle("Reading Stats")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    ShareLink(item: stats.shareSummary(usesMetric: usesMetric)) {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(palette.primaryText)
                    }
                    .accessibilityLabel("Share Reading Stats")

                    Menu {
                        Button {
                            isShowingRankLadder = true
                        } label: {
                            Label("All Rank Tiers", systemImage: "trophy")
                        }

                        Divider()

                        Button(role: .destructive) {
                            isShowingResetConfirmation = true
                        } label: {
                            Label("Reset Stats", systemImage: "arrow.counterclockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(palette.primaryText)
                    }
                    .accessibilityLabel("Stats Options")
                }
            }
            .confirmationDialog(
                "Reset all reading stats?",
                isPresented: $isShowingResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Reset Stats", role: .destructive) {
                    env.resetUsageStats()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This clears your scroll distance, streaks, badges, and activity counters.")
            }
            .sheet(isPresented: $isShowingRankLadder) {
                RankTiersSheet(stats: stats, palette: palette)
                    .tint(palette.accent)
            }
            .onAppear {
                env.flushUsageStats()
            }
    }

    // MARK: - Hero Rank & Distance Card

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Button {
                    PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
                    isShowingRankLadder = true
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.accent.opacity(0.16))
                                .frame(width: 46, height: 46)
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(palette.accent.opacity(0.32), lineWidth: 1)
                                .frame(width: 46, height: 46)
                            Image(systemName: stats.currentRank.systemImage)
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(palette.accent)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(stats.currentRank.title)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(palette.primaryText)
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(palette.tertiaryText)
                            }
                            Text(stats.currentRank.tagline)
                                .font(.system(size: 13, design: typography.design))
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(2)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactileButtonStyle(pressedScale: 0.98))

                Spacer(minLength: 6)

                unitTogglePill
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(stats.xp.formatted()) XP")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .monospacedDigit()
                    Spacer()
                    Text(UsageStatsPresentation.nextRankLabel(for: stats))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.tertiaryText)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                StatsProgressBar(
                    progress: stats.rankProgress,
                    trackColor: palette.elevatedSurface,
                    fillColor: palette.accent,
                    height: 6
                )
            }

            Rectangle()
                .fill(palette.separator.opacity(0.75))
                .frame(height: 0.5)

            VStack(alignment: .leading, spacing: 6) {
                Text("TOTAL SCROLL DISTANCE")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(palette.tertiaryText)

                Text(stats.formattedDistance(usesMetric: usesMetric))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.primaryText)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(
                        HNMotion.adaptive(HNMotion.quick, reduceMotion: reduceMotion),
                        value: usesMetric
                    )

                HStack(spacing: 7) {
                    Image(systemName: stats.primaryDistanceComparison.systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.accent)
                    Text(UsageStatsPresentation.primaryComparisonCaption(for: stats))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .monospacedDigit()
                }
            }

            HStack(spacing: 0) {
                streakMetricColumn(
                    value: "\(stats.effectiveCurrentStreak())d",
                    label: "Current Streak"
                )
                Rectangle()
                    .fill(palette.separator.opacity(0.8))
                    .frame(width: 0.5, height: 28)
                streakMetricColumn(
                    value: "\(stats.longestStreakDays)d",
                    label: "Best Streak"
                )
                Rectangle()
                    .fill(palette.separator.opacity(0.8))
                    .frame(width: 0.5, height: 28)
                streakMetricColumn(
                    value: stats.totalActiveDays.formatted(),
                    label: "Active Days"
                )
            }
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.elevatedSurface)
            )
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(palette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(palette.separator.opacity(palette.isDark ? 0.9 : 0.7), lineWidth: 1)
                )
        )
    }

    private var unitTogglePill: some View {
        HStack(spacing: 2) {
            unitButton(label: "km/m", isSelected: usesMetric) {
                setMetric(true)
            }
            unitButton(label: "mi/ft", isSelected: !usesMetric) {
                setMetric(false)
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(palette.elevatedSurface)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Distance Units")
    }

    private func unitButton(label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isSelected ? .white : palette.secondaryText)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background {
                    if isSelected {
                        if reduceMotion {
                            Capsule().fill(palette.accent)
                        } else {
                            Capsule()
                                .fill(palette.accent)
                                .matchedGeometryEffect(id: "unitToggle", in: unitToggleNamespace)
                        }
                    }
                }
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func setMetric(_ metric: Bool) {
        guard usesMetric != metric else { return }
        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
        withAnimation(HNMotion.adaptive(HNMotion.quick, reduceMotion: reduceMotion)) {
            usesMetric = metric
        }
    }

    private func streakMetricColumn(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(palette.primaryText)
                .monospacedDigit()
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.tertiaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Distance Equivalents Section

    private var distanceEquivalentsSection: some View {
        let comparisons = stats.distanceComparisons
        let primaryID = stats.primaryDistanceComparison.id

        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: "Distance Equivalents",
                subtitle: "Your thumb mileage in real-world objects"
            )

            VStack(spacing: 0) {
                ForEach(Array(comparisons.enumerated()), id: \.element.id) { index, item in
                    let isPrimary = item.id == primaryID && stats.scrolledMeters >= 0.01
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(palette.accent.opacity(isPrimary ? 0.2 : 0.12))
                                .frame(width: 32, height: 32)
                            Image(systemName: item.systemImage)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.accent)
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(item.title)
                                    .font(.system(size: 14.5, weight: isPrimary ? .semibold : .medium))
                                    .foregroundStyle(palette.primaryText)
                                if isPrimary {
                                    Text("Best fit")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            Capsule().fill(palette.accent.opacity(0.14))
                                        )
                                }
                            }
                            Text(UsageStatsPresentation.comparisonUnitSize(item, usesMetric: usesMetric))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.tertiaryText)
                                .monospacedDigit()
                        }

                        Spacer(minLength: 8)

                        Text(item.formattedCount)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(item.count > 0 ? palette.primaryText : palette.tertiaryText)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    if index < comparisons.count - 1 {
                        Rectangle()
                            .fill(palette.separator.opacity(0.65))
                            .frame(height: 0.5)
                            .padding(.leading, 58)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                palette.separator.opacity(palette.isDark ? 0.85 : 0.65),
                                lineWidth: 1
                            )
                    )
            )
        }
    }

    // MARK: - Activity Bento Grid

    private var activityBentoSection: some View {
        let tiles = UsageStatsPresentation.activityTiles(for: stats)

        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: "Activity Breakdown",
                subtitle: "Every tap, rabbit hole, and collapse"
            )

            LazyVGrid(columns: twoColumnGrid, spacing: 10) {
                ForEach(tiles) { tile in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: tile.systemImage)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(tile.isActive ? palette.accent : palette.tertiaryText)
                                .frame(width: 16)
                            Text(tile.title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.88)
                        }

                        Text(tile.value)
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .foregroundStyle(tile.isActive ? palette.primaryText : palette.tertiaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        if let subtitle = tile.subtitle {
                            Text(subtitle)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.tertiaryText)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(palette.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(
                                        palette.separator.opacity(palette.isDark ? 0.85 : 0.65),
                                        lineWidth: 1
                                    )
                            )
                    )
                }
            }
        }
    }

    // MARK: - Milestones / Badges

    private var achievementsSection: some View {
        let badges = stats.achievements

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                sectionHeader(
                    title: "Milestones",
                    subtitle: "Unlock badges as you read and explore"
                )
                Spacer()
                Text("\(stats.unlockedAchievementCount)/\(badges.count)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.accent)
                    .monospacedDigit()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(palette.accent.opacity(0.14))
                    )
            }

            LazyVGrid(columns: twoColumnGrid, spacing: 10) {
                ForEach(badges) { badge in
                    achievementCard(badge)
                }
            }
        }
    }

    private func achievementCard(_ badge: UsageStats.Achievement) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            badge.isUnlocked
                                ? palette.accent.opacity(0.16)
                                : palette.elevatedSurface
                        )
                        .frame(width: 32, height: 32)
                    Image(systemName: badge.systemImage)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(badge.isUnlocked ? palette.accent : palette.tertiaryText)
                }

                Spacer(minLength: 6)

                if badge.isUnlocked {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.accent)
                } else {
                    Text(badge.progressLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.tertiaryText)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(badge.title)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(badge.isUnlocked ? palette.primaryText : palette.secondaryText)
                    .lineLimit(1)
                Text(badge.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(badge.isUnlocked ? palette.secondaryText : palette.tertiaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 2)

            if badge.isUnlocked {
                Text("Unlocked")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.accent)
            } else {
                StatsProgressBar(
                    progress: badge.progress,
                    trackColor: palette.elevatedSurface,
                    fillColor: palette.accent.opacity(0.75),
                    height: 4
                )
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(badge.isUnlocked ? palette.accent.opacity(0.05) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            badge.isUnlocked
                                ? palette.accent.opacity(0.45)
                                : palette.separator.opacity(palette.isDark ? 0.85 : 0.65),
                            lineWidth: 1
                        )
                )
        )
    }

    // MARK: - Footer

    private var footerSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                Text("Tracking since \(stats.firstUsedAt.formatted(date: .abbreviated, time: .omitted))")
                if env.settings.syncSettingsToiCloud {
                    Text("-")
                    Label("Synced with iCloud", systemImage: "icloud")
                        .labelStyle(.titleAndIcon)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(palette.tertiaryText)
            .multilineTextAlignment(.center)

            Button(role: .destructive) {
                isShowingResetConfirmation = true
            } label: {
                Text("Reset Stats")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(palette.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(palette.separator.opacity(0.75), lineWidth: 1)
                            )
                    )
            }
            .buttonStyle(TactileButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 16)
    }

    private func sectionHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 17, weight: .bold, design: typography.design))
                .foregroundStyle(palette.primaryText)
            Text(subtitle)
                .font(.system(size: 12.5, design: typography.design))
                .foregroundStyle(palette.tertiaryText)
        }
    }
}

/// Fixed-height capsule progress bar with zero layout shift.
private struct StatsProgressBar: View {
    let progress: Double
    let trackColor: Color
    let fillColor: Color
    let height: CGFloat

    private var clamped: Double {
        min(1.0, max(0.0, progress))
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                Capsule()
                    .fill(fillColor)
                    .frame(width: max(clamped > 0 ? height : 0, proxy.size.width * clamped))
            }
        }
        .frame(height: height)
    }
}

/// Sheet presenting all 8 Toilet Hacker ranks from Lurker to HN Legend.
private struct RankTiersSheet: View {
    @Environment(\.dismiss) private var dismiss

    let stats: UsageStats
    let palette: ThemePalette

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(UsageStats.Rank.allRanks) { rank in
                        let isCurrent = rank.id == stats.currentRank.id
                        let isUnlocked = stats.xp >= rank.minXP

                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(
                                        isCurrent
                                            ? palette.accent.opacity(0.2)
                                            :
                                            (isUnlocked ? palette.accent.opacity(0.1) : palette
                                                .elevatedSurface)
                                    )
                                    .frame(width: 38, height: 38)
                                Image(systemName: rank.systemImage)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(isUnlocked ? palette.accent : palette.tertiaryText)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(rank.title)
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(
                                            isUnlocked ? palette.primaryText : palette
                                                .secondaryText
                                        )
                                    if isCurrent {
                                        Text("Current")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(palette.accent))
                                    }
                                }
                                Text(rank.tagline)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.tertiaryText)
                            }

                            Spacer(minLength: 8)

                            Text("\(rank.minXP.formatted()) XP")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(isUnlocked ? palette.accent : palette.tertiaryText)
                                .monospacedDigit()
                        }
                        .padding(13)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(palette.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(
                                            isCurrent
                                                ? palette.accent.opacity(0.55)
                                                : palette.separator.opacity(0.65),
                                            lineWidth: isCurrent ? 1.5 : 1
                                        )
                                )
                        )
                    }
                }
                .padding(16)
            }
            .background(palette.background)
            .navigationTitle("Rank Tiers")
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
