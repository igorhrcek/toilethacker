import Foundation
import Testing
@testable import HNCore
@testable import HNUI

@Suite("UsageStats UI Presentation")
struct UsageStatsUITests {
    @Test func primaryComparisonCaptionHandlesZeroAndNonZeroDistance() {
        let empty = UsageStats()
        #expect(
            UsageStatsPresentation.primaryComparisonCaption(for: empty)
                == "Scroll feeds and threads to log distance"
        )

        // ~30.5 m = 1 Toilet Paper Roll
        let oneRollPoints = 30.5 / UsageStats.metersPerPoint
        let oneRoll = UsageStats(scrolledPoints: oneRollPoints)
        let caption = UsageStatsPresentation.primaryComparisonCaption(for: oneRoll)
        #expect(caption == "Equivalent to 1.0 Toilet Paper Roll")
        #expect(!caption.contains("\u{2014}"))
    }

    @Test func nextRankLabelShowsRemainingXPAndMaxRank() {
        let fresh = UsageStats()
        #expect(
            UsageStatsPresentation.nextRankLabel(for: fresh)
                == "Next: Front Page Regular (150 XP left)"
        )

        let legend = UsageStats(storiesSubmitted: 2000)
        #expect(legend.nextRank == nil)
        #expect(UsageStatsPresentation.nextRankLabel(for: legend) == "Top rank unlocked")
    }

    @Test func activityTilesCoverAllFourteenCountersWithSubtitles() {
        let stats = UsageStats(
            storiesRead: 12,
            articlesOpened: 7,
            threadsOpened: 9,
            commentsCollapsed: 25,
            commentsSkippedByCollapse: 84,
            upvotesGiven: 6,
            commentsPosted: 2,
            storiesSubmitted: 1,
            bookmarksSaved: 4,
            searchesRun: 5,
            storiesHidden: 3,
            deepestThreadDepth: 11,
            largestThreadComments: 420,
            feedRefreshes: 15,
            sessionsCount: 8,
            lateNightSessions: 2
        )

        let tiles = UsageStatsPresentation.activityTiles(for: stats)
        #expect(tiles.count == 14)

        let collapsedTile = tiles.first(where: { $0.id == "comments_collapsed" })
        #expect(collapsedTile?.value == "25")
        #expect(collapsedTile?.subtitle == "84 replies skipped")

        let sessionsTile = tiles.first(where: { $0.id == "sessions" })
        #expect(sessionsTile?.value == "8")
        #expect(sessionsTile?.subtitle == "2 late-night")

        let deepestTile = tiles.first(where: { $0.id == "deepest_thread" })
        #expect(deepestTile?.value == "11 levels")

        let biggestTile = tiles.first(where: { $0.id == "biggest_thread" })
        #expect(biggestTile?.value == "420 comments")

        for tile in tiles {
            #expect(tile.isActive == true)
            #expect(!tile.title.contains("\u{2014}"))
        }
    }

    @Test func comparisonUnitSizesFormatMetricAndImperial() throws {
        let stats = UsageStats()
        let comparisons = stats.distanceComparisons
        let sheets = try #require(comparisons.first(where: { $0.id == "tp_sheets" }))
        let rolls = try #require(comparisons.first(where: { $0.id == "tp_rolls" }))
        let marathons = try #require(comparisons.first(where: { $0.id == "marathons" }))

        #expect(UsageStatsPresentation.comparisonUnitSize(sheets, usesMetric: true) == "0.10 m each")
        #expect(UsageStatsPresentation.comparisonUnitSize(sheets, usesMetric: false) == "4.0 in each")
        #expect(UsageStatsPresentation.comparisonUnitSize(rolls, usesMetric: true) == "30.5 m each")
        #expect(UsageStatsPresentation.comparisonUnitSize(rolls, usesMetric: false) == "100 ft each")
        #expect(UsageStatsPresentation.comparisonUnitSize(marathons, usesMetric: true) == "42.2 km each")
        #expect(UsageStatsPresentation.comparisonUnitSize(marathons, usesMetric: false) == "26.2 mi each")
    }
}
