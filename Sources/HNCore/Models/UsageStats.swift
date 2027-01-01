import Foundation

/// Local and iCloud-synced gamified usage statistics for Toilet Hacker.
public struct UsageStats: Codable, Sendable, Equatable {

    // MARK: - Distance Constants

    /// Standard 3x iPhone OLED physical density (~460 PPI / 3).
    public static let pointsPerInch: Double = 153.3
    public static let metersPerPoint: Double = 0.0254 / pointsPerInch

    // MARK: - Nested Types

    public struct DistanceComparison: Identifiable, Sendable, Equatable {
        public let id: String
        public let title: String
        public let singularTitle: String
        public let unitMeters: Double
        public let systemImage: String
        public let count: Double
        public let formattedCount: String

        public init(
            id: String,
            title: String,
            singularTitle: String,
            unitMeters: Double,
            systemImage: String,
            count: Double,
            formattedCount: String
        ) {
            self.id = id
            self.title = title
            self.singularTitle = singularTitle
            self.unitMeters = unitMeters
            self.systemImage = systemImage
            self.count = count
            self.formattedCount = formattedCount
        }
    }

    public struct Rank: Identifiable, Sendable, Equatable {
        public let id: String
        public let title: String
        public let tagline: String
        public let minXP: Int
        public let systemImage: String

        public init(
            id: String,
            title: String,
            tagline: String,
            minXP: Int,
            systemImage: String
        ) {
            self.id = id
            self.title = title
            self.tagline = tagline
            self.minXP = minXP
            self.systemImage = systemImage
        }

        public static let allRanks: [Rank] = [
            Rank(
                id: "lurker",
                title: "Lurker",
                tagline: "Fresh off the front page",
                minXP: 0,
                systemImage: "eye"
            ),
            Rank(
                id: "front_page_regular",
                title: "Front Page Regular",
                tagline: "Refreshing before coffee",
                minXP: 150,
                systemImage: "newspaper"
            ),
            Rank(
                id: "porcelain_browser",
                title: "Porcelain Browser",
                tagline: "Just one more thread",
                minXP: 500,
                systemImage: "scroll"
            ),
            Rank(
                id: "thread_diver",
                title: "Thread Diver",
                tagline: "Six levels deep and counting",
                minXP: 1500,
                systemImage: "arrow.down.to.line"
            ),
            Rank(
                id: "karma_farmer",
                title: "Karma Farmer",
                tagline: "Generous with the orange arrows",
                minXP: 4000,
                systemImage: "arrow.up.circle"
            ),
            Rank(
                id: "stall_architect",
                title: "Stall Architect",
                tagline: "Built a whole reading ritual",
                minXP: 10000,
                systemImage: "building.2"
            ),
            Rank(
                id: "principal_doomscroller",
                title: "Principal Doomscroller",
                tagline: "Measured in kilometers, not minutes",
                minXP: 25000,
                systemImage: "flame"
            ),
            Rank(
                id: "hn_legend",
                title: "HN Legend",
                tagline: "Basically lives on news.ycombinator.com",
                minXP: 60000,
                systemImage: "crown"
            ),
        ]
    }

    public struct Achievement: Identifiable, Sendable, Equatable {
        public let id: String
        public let title: String
        public let subtitle: String
        public let systemImage: String
        public let progress: Double
        public let progressLabel: String
        public let isUnlocked: Bool

        public init(
            id: String,
            title: String,
            subtitle: String,
            systemImage: String,
            progress: Double,
            progressLabel: String,
            isUnlocked: Bool
        ) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.systemImage = systemImage
            self.progress = progress
            self.progressLabel = progressLabel
            self.isUnlocked = isUnlocked
        }
    }

    // MARK: - Stored Properties

    public var scrolledPoints: Double
    public var storiesRead: Int
    public var articlesOpened: Int
    public var threadsOpened: Int
    public var commentsCollapsed: Int
    public var commentsSkippedByCollapse: Int
    public var upvotesGiven: Int
    public var commentsPosted: Int
    public var storiesSubmitted: Int
    public var bookmarksSaved: Int
    public var searchesRun: Int
    public var storiesHidden: Int
    public var deepestThreadDepth: Int
    public var largestThreadComments: Int
    public var feedRefreshes: Int
    public var sessionsCount: Int
    public var lateNightSessions: Int
    public var firstUsedAt: Date
    public var lastActiveDay: String?
    public var currentStreakDays: Int
    public var longestStreakDays: Int
    public var totalActiveDays: Int
    public var lastSessionStartedAt: Date?
    public var resetAt: Date?

    public init(
        scrolledPoints: Double = 0,
        storiesRead: Int = 0,
        articlesOpened: Int = 0,
        threadsOpened: Int = 0,
        commentsCollapsed: Int = 0,
        commentsSkippedByCollapse: Int = 0,
        upvotesGiven: Int = 0,
        commentsPosted: Int = 0,
        storiesSubmitted: Int = 0,
        bookmarksSaved: Int = 0,
        searchesRun: Int = 0,
        storiesHidden: Int = 0,
        deepestThreadDepth: Int = 0,
        largestThreadComments: Int = 0,
        feedRefreshes: Int = 0,
        sessionsCount: Int = 0,
        lateNightSessions: Int = 0,
        firstUsedAt: Date = Date(),
        lastActiveDay: String? = nil,
        currentStreakDays: Int = 0,
        longestStreakDays: Int = 0,
        totalActiveDays: Int = 0,
        lastSessionStartedAt: Date? = nil,
        resetAt: Date? = nil
    ) {
        self.scrolledPoints = scrolledPoints
        self.storiesRead = storiesRead
        self.articlesOpened = articlesOpened
        self.threadsOpened = threadsOpened
        self.commentsCollapsed = commentsCollapsed
        self.commentsSkippedByCollapse = commentsSkippedByCollapse
        self.upvotesGiven = upvotesGiven
        self.commentsPosted = commentsPosted
        self.storiesSubmitted = storiesSubmitted
        self.bookmarksSaved = bookmarksSaved
        self.searchesRun = searchesRun
        self.storiesHidden = storiesHidden
        self.deepestThreadDepth = deepestThreadDepth
        self.largestThreadComments = largestThreadComments
        self.feedRefreshes = feedRefreshes
        self.sessionsCount = sessionsCount
        self.lateNightSessions = lateNightSessions
        self.firstUsedAt = firstUsedAt
        self.lastActiveDay = lastActiveDay
        self.currentStreakDays = currentStreakDays
        self.longestStreakDays = longestStreakDays
        self.totalActiveDays = totalActiveDays
        self.lastSessionStartedAt = lastSessionStartedAt
        self.resetAt = resetAt
    }

    /// Backward-compatible decoding so future fields never break persisted stats.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scrolledPoints = try c.decodeIfPresent(Double.self, forKey: .scrolledPoints) ?? 0
        storiesRead = try c.decodeIfPresent(Int.self, forKey: .storiesRead) ?? 0
        articlesOpened = try c.decodeIfPresent(Int.self, forKey: .articlesOpened) ?? 0
        threadsOpened = try c.decodeIfPresent(Int.self, forKey: .threadsOpened) ?? 0
        commentsCollapsed = try c.decodeIfPresent(Int.self, forKey: .commentsCollapsed) ?? 0
        commentsSkippedByCollapse = try c
            .decodeIfPresent(Int.self, forKey: .commentsSkippedByCollapse) ?? 0
        upvotesGiven = try c.decodeIfPresent(Int.self, forKey: .upvotesGiven) ?? 0
        commentsPosted = try c.decodeIfPresent(Int.self, forKey: .commentsPosted) ?? 0
        storiesSubmitted = try c.decodeIfPresent(Int.self, forKey: .storiesSubmitted) ?? 0
        bookmarksSaved = try c.decodeIfPresent(Int.self, forKey: .bookmarksSaved) ?? 0
        searchesRun = try c.decodeIfPresent(Int.self, forKey: .searchesRun) ?? 0
        storiesHidden = try c.decodeIfPresent(Int.self, forKey: .storiesHidden) ?? 0
        deepestThreadDepth = try c.decodeIfPresent(Int.self, forKey: .deepestThreadDepth) ?? 0
        largestThreadComments = try c.decodeIfPresent(Int.self, forKey: .largestThreadComments) ?? 0
        feedRefreshes = try c.decodeIfPresent(Int.self, forKey: .feedRefreshes) ?? 0
        sessionsCount = try c.decodeIfPresent(Int.self, forKey: .sessionsCount) ?? 0
        lateNightSessions = try c.decodeIfPresent(Int.self, forKey: .lateNightSessions) ?? 0
        firstUsedAt = try c.decodeIfPresent(Date.self, forKey: .firstUsedAt) ?? Date()
        lastActiveDay = try c.decodeIfPresent(String.self, forKey: .lastActiveDay)
        currentStreakDays = try c.decodeIfPresent(Int.self, forKey: .currentStreakDays) ?? 0
        longestStreakDays = try c.decodeIfPresent(Int.self, forKey: .longestStreakDays) ?? 0
        totalActiveDays = try c.decodeIfPresent(Int.self, forKey: .totalActiveDays) ?? 0
        lastSessionStartedAt = try c.decodeIfPresent(Date.self, forKey: .lastSessionStartedAt)
        resetAt = try c.decodeIfPresent(Date.self, forKey: .resetAt)
    }

    // MARK: - Distance Conversion

    public var scrolledMeters: Double {
        max(0, scrolledPoints) * Self.metersPerPoint
    }

    public var scrolledCentimeters: Double {
        scrolledMeters * 100.0
    }

    public var scrolledKilometers: Double {
        scrolledMeters / 1000.0
    }

    public var scrolledFeet: Double {
        scrolledMeters / 0.3048
    }

    public var scrolledMiles: Double {
        scrolledMeters / 1609.344
    }

    public func formattedDistance(usesMetric: Bool) -> String {
        if usesMetric {
            if scrolledMeters < 1.0 {
                return "\(Int(scrolledCentimeters.rounded())) cm"
            }
            if scrolledMeters < 1000.0 {
                return String(format: "%.1f m", scrolledMeters)
            }
            return String(format: "%.2f km", scrolledKilometers)
        } else {
            if scrolledFeet < 1.0 {
                let inches = scrolledMeters / 0.0254
                if inches < 0.05 {
                    return "0 in"
                }
                return String(format: "%.1f in", inches)
            }
            if scrolledFeet < 528.0 {
                return "\(Int(scrolledFeet.rounded())) ft"
            }
            return String(format: "%.2f mi", scrolledMiles)
        }
    }

    private struct ComparisonSpec {
        let id: String
        let title: String
        let singularTitle: String
        let unitMeters: Double
        let systemImage: String
    }

    private static let comparisonCatalog: [ComparisonSpec] = [
        ComparisonSpec(
            id: "tp_sheets",
            title: "Toilet Paper Sheets",
            singularTitle: "Toilet Paper Sheet",
            unitMeters: 0.1016,
            systemImage: "scroll"
        ),
        ComparisonSpec(
            id: "bananas",
            title: "Bananas",
            singularTitle: "Banana",
            unitMeters: 0.178,
            systemImage: "leaf"
        ),
        ComparisonSpec(
            id: "blue_whales",
            title: "Blue Whales",
            singularTitle: "Blue Whale",
            unitMeters: 25.0,
            systemImage: "water.waves"
        ),
        ComparisonSpec(
            id: "tp_rolls",
            title: "Toilet Paper Rolls",
            singularTitle: "Toilet Paper Roll",
            unitMeters: 30.5,
            systemImage: "scroll.fill"
        ),
        ComparisonSpec(
            id: "football_fields",
            title: "Football Fields",
            singularTitle: "Football Field",
            unitMeters: 91.44,
            systemImage: "sportscourt"
        ),
        ComparisonSpec(
            id: "eiffel_towers",
            title: "Eiffel Towers",
            singularTitle: "Eiffel Tower",
            unitMeters: 330.0,
            systemImage: "building.columns"
        ),
        ComparisonSpec(
            id: "everests",
            title: "Mount Everests",
            singularTitle: "Mount Everest",
            unitMeters: 8848.86,
            systemImage: "mountain.2"
        ),
        ComparisonSpec(
            id: "marathons",
            title: "Marathons",
            singularTitle: "Marathon",
            unitMeters: 42195.0,
            systemImage: "figure.run"
        ),
    ]

    public var distanceComparisons: [DistanceComparison] {
        let meters = scrolledMeters
        return Self.comparisonCatalog.map { spec in
            let count = meters / spec.unitMeters
            return DistanceComparison(
                id: spec.id,
                title: spec.title,
                singularTitle: spec.singularTitle,
                unitMeters: spec.unitMeters,
                systemImage: spec.systemImage,
                count: count,
                formattedCount: Self.formatComparisonCount(count)
            )
        }
    }

    /// Picks Toilet Paper Rolls once >= 0.1 rolls (3.05 m), scaling up to higher landmarks
    /// when >= 1.0 of that landmark, or Toilet Paper Sheets below 0.1 rolls.
    public var primaryDistanceComparison: DistanceComparison {
        let all = distanceComparisons
        let landmarkOrder = ["marathons", "everests", "eiffel_towers", "football_fields"]
        for landmarkID in landmarkOrder {
            if let match = all.first(where: { $0.id == landmarkID && $0.count >= 1.0 }) {
                return match
            }
        }
        if let rolls = all.first(where: { $0.id == "tp_rolls" && $0.count >= 0.1 }) {
            return rolls
        }
        return all[0]
    }

    private static func formatComparisonCount(_ count: Double) -> String {
        if count <= 0 {
            return "0"
        }
        if count < 0.01 {
            return "<0.01"
        }
        if count < 1.0 {
            return String(format: "%.2f", count)
        }
        if count < 100.0 {
            return String(format: "%.1f", count)
        }
        let rounded = Int(count.rounded())
        if rounded < 1000 {
            return "\(rounded)"
        }
        return rounded.formatted(.number.grouping(.automatic))
    }

    // MARK: - Streaks & Activity

    public mutating func recordActivity(at date: Date = Date(), calendar: Calendar = .current) {
        let todayKey = Self.dayKey(for: date, calendar: calendar)

        if let previousDay = lastActiveDay {
            if todayKey > previousDay {
                totalActiveDays += 1
                if let yesterday = calendar.date(
                    byAdding: .day,
                    value: -1,
                    to: calendar.startOfDay(for: date)
                ), Self.dayKey(for: yesterday, calendar: calendar) == previousDay {
                    currentStreakDays += 1
                } else {
                    currentStreakDays = 1
                }
                longestStreakDays = max(longestStreakDays, currentStreakDays)
                lastActiveDay = todayKey
            }
        } else {
            lastActiveDay = todayKey
            totalActiveDays = max(totalActiveDays, 1)
            currentStreakDays = max(currentStreakDays, 1)
            longestStreakDays = max(longestStreakDays, currentStreakDays)
        }

        let isNewSession = lastSessionStartedAt.map { date.timeIntervalSince($0) >= 900 } ?? true
        if isNewSession {
            sessionsCount += 1
            lastSessionStartedAt = date
            let hour = calendar.component(.hour, from: date)
            if (0 ..< 5).contains(hour) {
                lateNightSessions += 1
            }
        }
    }

    /// Returns `currentStreakDays` only if `lastActiveDay` is today or yesterday in `calendar`, else `0`.
    public func effectiveCurrentStreak(at date: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let lastActiveDay, currentStreakDays > 0 else { return 0 }
        let todayKey = Self.dayKey(for: date, calendar: calendar)
        if lastActiveDay == todayKey {
            return currentStreakDays
        }
        if let yesterday = calendar.date(
            byAdding: .day,
            value: -1,
            to: calendar.startOfDay(for: date)
        ), lastActiveDay == Self.dayKey(for: yesterday, calendar: calendar) {
            return currentStreakDays
        }
        return 0
    }

    private static func dayKey(for date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            comps.year ?? 1970,
            comps.month ?? 1,
            comps.day ?? 1
        )
    }

    // MARK: - XP, Ranks & Achievements

    public var xp: Int {
        storiesRead * 5
            + articlesOpened * 4
            + threadsOpened * 3
            + Int(scrolledMeters * 2)
            + commentsCollapsed * 2
            + upvotesGiven * 10
            + bookmarksSaved * 8
            + searchesRun * 4
            + commentsPosted * 35
            + storiesSubmitted * 50
            + totalActiveDays * 20
    }

    public var currentRank: Rank {
        let currentXP = xp
        return Rank.allRanks.last(where: { currentXP >= $0.minXP }) ?? Rank.allRanks[0]
    }

    public var nextRank: Rank? {
        let currentXP = xp
        return Rank.allRanks.first(where: { $0.minXP > currentXP })
    }

    public var rankProgress: Double {
        guard let next = nextRank else { return 1.0 }
        let current = currentRank
        let span = max(1, next.minXP - current.minXP)
        let gained = max(0, xp - current.minXP)
        return min(1.0, Double(gained) / Double(span))
    }

    public var achievements: [Achievement] {
        let meters = scrolledMeters
        return [
            Self.makeDistanceAchievement(
                AchievementSpec(
                    id: "first_roll",
                    title: "First Roll",
                    subtitle: "Scroll 1 toilet paper roll (30.5 m)",
                    systemImage: "scroll.fill"
                ),
                currentMeters: meters,
                targetMeters: 30.5
            ),
            Self.makeDistanceAchievement(
                AchievementSpec(
                    id: "eiffel",
                    title: "Eiffel Scroller",
                    subtitle: "Scroll 330 m",
                    systemImage: "building.columns.fill"
                ),
                currentMeters: meters,
                targetMeters: 330.0
            ),
            Self.makeDistanceAchievement(
                AchievementSpec(
                    id: "thumb_km",
                    title: "Kilometer Club",
                    subtitle: "Scroll 1 km",
                    systemImage: "figure.run"
                ),
                currentMeters: meters,
                targetMeters: 1000.0
            ),
            Self.makeCountAchievement(
                AchievementSpec(
                    id: "century",
                    title: "Century Reader",
                    subtitle: "Read 100 stories",
                    systemImage: "book.closed.fill"
                ),
                current: storiesRead,
                target: 100
            ),
            Self.makeCountAchievement(
                AchievementSpec(
                    id: "rabbit_hole",
                    title: "Rabbit Hole",
                    subtitle: "Open a thread 10+ levels deep",
                    systemImage: "arrow.triangle.branch"
                ),
                current: deepestThreadDepth,
                target: 10
            ),
            Self.makeCountAchievement(
                AchievementSpec(
                    id: "megathread",
                    title: "Megathread Survivor",
                    subtitle: "Open a thread with 500+ comments",
                    systemImage: "bubble.left.and.bubble.right.fill"
                ),
                current: largestThreadComments,
                target: 500
            ),
            Self.makeCountAchievement(
                AchievementSpec(
                    id: "collapser",
                    title: "Ruthless Collapser",
                    subtitle: "Collapse 100 comments",
                    systemImage: "arrow.down.right.and.arrow.up.left"
                ),
                current: commentsCollapsed,
                target: 100
            ),
            Self.makeCountAchievement(
                AchievementSpec(
                    id: "orange_arrow",
                    title: "Orange Arrow Energy",
                    subtitle: "Give 50 upvotes",
                    systemImage: "arrow.up.circle.fill"
                ),
                current: upvotesGiven,
                target: 50
            ),
            Self.makeCountAchievement(
                AchievementSpec(
                    id: "arena",
                    title: "In the Arena",
                    subtitle: "Post 10 comments",
                    systemImage: "text.bubble.fill"
                ),
                current: commentsPosted,
                target: 10
            ),
            Self.makeCountAchievement(
                AchievementSpec(
                    id: "archivist",
                    title: "Archivist",
                    subtitle: "Save 25 bookmarks",
                    systemImage: "bookmark.fill"
                ),
                current: bookmarksSaved,
                target: 25
            ),
            Self.makeCountAchievement(
                AchievementSpec(
                    id: "week_streak",
                    title: "7-Day Ritual",
                    subtitle: "Reach a 7-day streak",
                    systemImage: "flame.fill"
                ),
                current: longestStreakDays,
                target: 7
            ),
            Self.makeCountAchievement(
                AchievementSpec(
                    id: "night_owl",
                    title: "3 AM Debugger",
                    subtitle: "Start 3 late-night sessions (midnight - 5 AM)",
                    systemImage: "moon.stars.fill"
                ),
                current: lateNightSessions,
                target: 3
            ),
        ]
    }

    public var unlockedAchievementCount: Int {
        achievements.reduce(0) { $0 + ($1.isUnlocked ? 1 : 0) }
    }

    public var hasAnyActivity: Bool {
        scrolledPoints > 0
            || storiesRead > 0
            || articlesOpened > 0
            || threadsOpened > 0
            || commentsCollapsed > 0
            || upvotesGiven > 0
            || commentsPosted > 0
            || storiesSubmitted > 0
            || bookmarksSaved > 0
            || searchesRun > 0
            || storiesHidden > 0
            || feedRefreshes > 0
            || sessionsCount > 0
            || totalActiveDays > 0
    }

    private struct AchievementSpec {
        let id: String
        let title: String
        let subtitle: String
        let systemImage: String
    }

    private static func makeCountAchievement(
        _ spec: AchievementSpec,
        current: Int,
        target: Int
    ) -> Achievement {
        let clamped = min(max(0, current), target)
        let progress = min(1.0, Double(clamped) / Double(max(1, target)))
        return Achievement(
            id: spec.id,
            title: spec.title,
            subtitle: spec.subtitle,
            systemImage: spec.systemImage,
            progress: progress,
            progressLabel: "\(clamped)/\(target)",
            isUnlocked: current >= target
        )
    }

    private static func makeDistanceAchievement(
        _ spec: AchievementSpec,
        currentMeters: Double,
        targetMeters: Double
    ) -> Achievement {
        let clamped = min(max(0, currentMeters), targetMeters)
        let progress = min(1.0, clamped / max(0.001, targetMeters))
        let targetText = if targetMeters >= 1000 {
            String(format: "%.0f km", targetMeters / 1000.0)
        } else if targetMeters.truncatingRemainder(dividingBy: 1) == 0 {
            String(format: "%.0f m", targetMeters)
        } else {
            String(format: "%.1f m", targetMeters)
        }
        let currentText = if targetMeters >= 1000, clamped >= 1000 {
            String(format: "%.2f km", clamped / 1000.0)
        } else {
            String(format: "%.1f m", clamped)
        }
        return Achievement(
            id: spec.id,
            title: spec.title,
            subtitle: spec.subtitle,
            systemImage: spec.systemImage,
            progress: progress,
            progressLabel: "\(currentText) / \(targetText)",
            isUnlocked: currentMeters >= targetMeters
        )
    }

    // MARK: - Share Summary

    public func shareSummary(usesMetric: Bool) -> String {
        let comparison = primaryDistanceComparison
        let unitTitle = comparison.count == 1.0 ? comparison.singularTitle : comparison.title
        let streak = effectiveCurrentStreak()
        return [
            "Toilet Hacker Stats - \(currentRank.title) (\(xp) XP)",
            "Scrolled: \(formattedDistance(usesMetric: usesMetric)) (\(comparison.formattedCount) \(unitTitle))",
            "Stories read: \(storiesRead) - Upvotes: \(upvotesGiven) - Comments collapsed: \(commentsCollapsed)",
            "Streak: \(streak)d (Best: \(longestStreakDays)d) - Badges: \(unlockedAchievementCount)/\(achievements.count)",
        ].joined(separator: "\n")
    }

    // MARK: - CRDT Merge & Reset

    /// Merges two `UsageStats` snapshots monotonically, honoring the newest `resetAt` if one was reset.
    public static func merged(_ lhs: UsageStats, _ rhs: UsageStats) -> UsageStats {
        let lhsReset = lhs.resetAt ?? .distantPast
        let rhsReset = rhs.resetAt ?? .distantPast
        if lhsReset > rhsReset {
            return lhs
        }
        if rhsReset > lhsReset {
            return rhs
        }

        let resolvedDay: String?
        let resolvedStreak: Int
        let resolvedSession: Date?

        switch (lhs.lastActiveDay, rhs.lastActiveDay) {
        case let (lDay?, rDay?):
            if lDay > rDay {
                resolvedDay = lDay
                resolvedStreak = lhs.currentStreakDays
                resolvedSession = lhs.lastSessionStartedAt
            } else if rDay > lDay {
                resolvedDay = rDay
                resolvedStreak = rhs.currentStreakDays
                resolvedSession = rhs.lastSessionStartedAt
            } else {
                resolvedDay = lDay
                resolvedStreak = max(lhs.currentStreakDays, rhs.currentStreakDays)
                resolvedSession = latestDate(lhs.lastSessionStartedAt, rhs.lastSessionStartedAt)
            }
        case let (lDay?, nil):
            resolvedDay = lDay
            resolvedStreak = lhs.currentStreakDays
            resolvedSession = lhs.lastSessionStartedAt
        case let (nil, rDay?):
            resolvedDay = rDay
            resolvedStreak = rhs.currentStreakDays
            resolvedSession = rhs.lastSessionStartedAt
        case (nil, nil):
            resolvedDay = nil
            resolvedStreak = max(lhs.currentStreakDays, rhs.currentStreakDays)
            resolvedSession = latestDate(lhs.lastSessionStartedAt, rhs.lastSessionStartedAt)
        }

        return UsageStats(
            scrolledPoints: max(lhs.scrolledPoints, rhs.scrolledPoints),
            storiesRead: max(lhs.storiesRead, rhs.storiesRead),
            articlesOpened: max(lhs.articlesOpened, rhs.articlesOpened),
            threadsOpened: max(lhs.threadsOpened, rhs.threadsOpened),
            commentsCollapsed: max(lhs.commentsCollapsed, rhs.commentsCollapsed),
            commentsSkippedByCollapse: max(lhs.commentsSkippedByCollapse, rhs.commentsSkippedByCollapse),
            upvotesGiven: max(lhs.upvotesGiven, rhs.upvotesGiven),
            commentsPosted: max(lhs.commentsPosted, rhs.commentsPosted),
            storiesSubmitted: max(lhs.storiesSubmitted, rhs.storiesSubmitted),
            bookmarksSaved: max(lhs.bookmarksSaved, rhs.bookmarksSaved),
            searchesRun: max(lhs.searchesRun, rhs.searchesRun),
            storiesHidden: max(lhs.storiesHidden, rhs.storiesHidden),
            deepestThreadDepth: max(lhs.deepestThreadDepth, rhs.deepestThreadDepth),
            largestThreadComments: max(lhs.largestThreadComments, rhs.largestThreadComments),
            feedRefreshes: max(lhs.feedRefreshes, rhs.feedRefreshes),
            sessionsCount: max(lhs.sessionsCount, rhs.sessionsCount),
            lateNightSessions: max(lhs.lateNightSessions, rhs.lateNightSessions),
            firstUsedAt: min(lhs.firstUsedAt, rhs.firstUsedAt),
            lastActiveDay: resolvedDay,
            currentStreakDays: resolvedStreak,
            longestStreakDays: max(lhs.longestStreakDays, rhs.longestStreakDays),
            totalActiveDays: max(lhs.totalActiveDays, rhs.totalActiveDays),
            lastSessionStartedAt: resolvedSession,
            resetAt: lhs.resetAt ?? rhs.resetAt
        )
    }

    private static func latestDate(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case let (l?, r?): max(l, r)
        case let (l?, nil): l
        case let (nil, r?): r
        case (nil, nil): nil
        }
    }
}
