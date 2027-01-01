import Foundation
import Testing
@testable import HNCore

struct UsageStatsTests {

    // MARK: - Distance Conversion & Formatting

    @Test func physicalDistanceConversionAccuracy() {
        var stats = UsageStats()
        // 153.3 points = 1 inch = 0.0254 m = 2.54 cm
        stats.scrolledPoints = UsageStats.pointsPerInch * 12.0 // 1 foot = 0.3048 m
        #expect(abs(stats.scrolledMeters - 0.3048) < 1e-9)
        #expect(abs(stats.scrolledCentimeters - 30.48) < 1e-6)
        #expect(abs(stats.scrolledFeet - 1.0) < 1e-9)

        // 1 mile = 5280 ft = 1609.344 m
        stats.scrolledPoints = 1609.344 / UsageStats.metersPerPoint
        #expect(abs(stats.scrolledMiles - 1.0) < 1e-9)
        #expect(abs(stats.scrolledKilometers - 1.609344) < 1e-9)
    }

    @Test func formattedDistanceAcrossMetricAndImperialThresholds() {
        func statsForMeters(_ meters: Double) -> UsageStats {
            UsageStats(scrolledPoints: meters / UsageStats.metersPerPoint)
        }

        // Metric
        #expect(statsForMeters(0).formattedDistance(usesMetric: true) == "0 cm")
        #expect(statsForMeters(0.42).formattedDistance(usesMetric: true) == "42 cm")
        #expect(statsForMeters(128.4).formattedDistance(usesMetric: true) == "128.4 m")
        #expect(statsForMeters(2340.0).formattedDistance(usesMetric: true) == "2.34 km")

        // Imperial
        #expect(statsForMeters(0).formattedDistance(usesMetric: false) == "0 in")
        #expect(statsForMeters(8.5 * 0.0254).formattedDistance(usesMetric: false) == "8.5 in")
        #expect(statsForMeters(142.0 * 0.3048).formattedDistance(usesMetric: false) == "142 ft")
        #expect(statsForMeters(1.42 * 1609.344).formattedDistance(usesMetric: false) == "1.42 mi")
    }

    @Test func distanceComparisonsCatalogAndPrimarySelection() {
        func statsForMeters(_ meters: Double) -> UsageStats {
            UsageStats(scrolledPoints: meters / UsageStats.metersPerPoint)
        }

        let catalogIDs = statsForMeters(10).distanceComparisons.map(\.id)
        #expect(catalogIDs == [
            "tp_sheets",
            "bananas",
            "blue_whales",
            "tp_rolls",
            "football_fields",
            "eiffel_towers",
            "everests",
            "marathons",
        ])

        // Below 0.1 TP rolls (3.05 m) -> TP sheets
        #expect(statsForMeters(1.0).primaryDistanceComparison.id == "tp_sheets")
        // >= 0.1 TP rolls -> TP rolls
        #expect(statsForMeters(3.05).primaryDistanceComparison.id == "tp_rolls")
        #expect(statsForMeters(50.0).primaryDistanceComparison.id == "tp_rolls")
        // >= 1 Football Field (91.44 m)
        #expect(statsForMeters(100.0).primaryDistanceComparison.id == "football_fields")
        // >= 1 Eiffel Tower (330 m)
        #expect(statsForMeters(350.0).primaryDistanceComparison.id == "eiffel_towers")
        // >= 1 Mount Everest (8848.86 m)
        #expect(statsForMeters(9000.0).primaryDistanceComparison.id == "everests")
        // >= 1 Marathon (42195 m)
        #expect(statsForMeters(43000.0).primaryDistanceComparison.id == "marathons")
    }

    // MARK: - Streaks & Sessions

    @Test func streaksSessionsAndLateNightTracking() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))

        func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
            let comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
            return try #require(calendar.date(from: comps))
        }

        var stats = UsageStats()
        let day1Morning = try makeDate(2026, 3, 10, 9, 0)
        stats.recordActivity(at: day1Morning, calendar: calendar)
        #expect(stats.lastActiveDay == "2026-03-10")
        #expect(stats.totalActiveDays == 1)
        #expect(stats.currentStreakDays == 1)
        #expect(stats.longestStreakDays == 1)
        #expect(stats.sessionsCount == 1)
        #expect(stats.lateNightSessions == 0)

        // Activity 10 minutes later is still the same session
        let day1Soon = try makeDate(2026, 3, 10, 9, 10)
        stats.recordActivity(at: day1Soon, calendar: calendar)
        #expect(stats.sessionsCount == 1)
        #expect(stats.totalActiveDays == 1)

        // Activity 20 minutes later starts a new session
        let day1Later = try makeDate(2026, 3, 10, 9, 20)
        stats.recordActivity(at: day1Later, calendar: calendar)
        #expect(stats.sessionsCount == 2)

        // Next day at 2:30 AM extends streak and counts as late-night session
        let day2LateNight = try makeDate(2026, 3, 11, 2, 30)
        stats.recordActivity(at: day2LateNight, calendar: calendar)
        #expect(stats.lastActiveDay == "2026-03-11")
        #expect(stats.totalActiveDays == 2)
        #expect(stats.currentStreakDays == 2)
        #expect(stats.longestStreakDays == 2)
        #expect(stats.sessionsCount == 3)
        #expect(stats.lateNightSessions == 1)

        // Effective streak holds on same day and next day, drops to 0 after a gap day
        #expect(stats.effectiveCurrentStreak(at: day2LateNight, calendar: calendar) == 2)
        let day3Check = try makeDate(2026, 3, 12, 18, 0)
        #expect(stats.effectiveCurrentStreak(at: day3Check, calendar: calendar) == 2)
        let day4Check = try makeDate(2026, 3, 13, 12, 0)
        #expect(stats.effectiveCurrentStreak(at: day4Check, calendar: calendar) == 0)

        // Recording activity after a missed day resets currentStreakDays to 1, preserves longest
        stats.recordActivity(at: day4Check, calendar: calendar)
        #expect(stats.currentStreakDays == 1)
        #expect(stats.longestStreakDays == 2)
        #expect(stats.totalActiveDays == 3)
    }

    // MARK: - XP, Ranks & Achievements

    @Test func xpAndRankProgression() {
        var stats = UsageStats()
        #expect(stats.xp == 0)
        #expect(stats.currentRank.id == "lurker")
        #expect(stats.nextRank?.id == "front_page_regular")
        #expect(stats.rankProgress == 0)

        stats.storiesRead = 10 // 50
        stats.articlesOpened = 5 // 20
        stats.threadsOpened = 4 // 12
        stats.scrolledPoints = 10.0 / UsageStats.metersPerPoint // 20
        stats.commentsCollapsed = 3 // 6
        stats.upvotesGiven = 2 // 20
        stats.bookmarksSaved = 1 // 8
        stats.searchesRun = 2 // 8
        stats.commentsPosted = 1 // 35
        stats.storiesSubmitted = 1 // 50
        stats.totalActiveDays = 2 // 40
        // Total XP = 50 + 20 + 12 + 20 + 6 + 20 + 8 + 8 + 35 + 50 + 40 = 269
        #expect(stats.xp == 269)
        #expect(stats.currentRank.id == "front_page_regular")
        #expect(stats.nextRank?.id == "porcelain_browser")
        let expectedProgress = Double(269 - 150) / Double(500 - 150)
        #expect(abs(stats.rankProgress - expectedProgress) < 1e-9)

        // Max rank
        stats.storiesSubmitted = 2000
        #expect(stats.currentRank.id == "hn_legend")
        #expect(stats.nextRank == nil)
        #expect(stats.rankProgress == 1.0)
    }

    @Test func achievementsUnlockAccurately() {
        let empty = UsageStats()
        #expect(empty.achievements.count == 12)
        #expect(empty.unlockedAchievementCount == 0)
        #expect(empty.hasAnyActivity == false)

        let maxed = UsageStats(
            scrolledPoints: 1200.0 / UsageStats.metersPerPoint,
            storiesRead: 120,
            commentsCollapsed: 150,
            upvotesGiven: 60,
            commentsPosted: 12,
            bookmarksSaved: 30,
            deepestThreadDepth: 12,
            largestThreadComments: 600,
            lateNightSessions: 4,
            longestStreakDays: 10
        )
        #expect(maxed.hasAnyActivity == true)
        #expect(maxed.unlockedAchievementCount == 12)
        let allUnlocked = maxed.achievements.allSatisfy(\.isUnlocked)
        #expect(allUnlocked)

        let summary = maxed.shareSummary(usesMetric: true)
        #expect(summary.contains("Toilet Hacker Stats -"))
        #expect(!summary.contains("\u{2014}"))
    }

    // MARK: - Codable Backward Compatibility

    @Test func backwardCompatibleDecodingForPartialStatsAndLegacyBackups() throws {
        let partialJSON = Data(#"{"storiesRead": 42, "upvotesGiven": 7}"#.utf8)
        let decoded = try JSONDecoder().decode(UsageStats.self, from: partialJSON)
        #expect(decoded.storiesRead == 42)
        #expect(decoded.upvotesGiven == 7)
        #expect(decoded.scrolledPoints == 0)
        #expect(decoded.commentsCollapsed == 0)
        #expect(decoded.resetAt == nil)

        // Legacy v1 ToiletHackerBackup JSON without usageStats key
        let legacyBackupJSON = Data(
            """
            {
              "version": 1,
              "exportedAt": 1750000000,
              "settings": {},
              "savedItemIDs": [101, 202]
            }
            """.utf8
        )
        let parsed = try SQLiteStore.parseImportBundle(legacyBackupJSON)
        #expect(parsed.settings != nil)
        #expect(parsed.itemIDs == [101, 202])
        #expect(parsed.usageStats == nil)
    }

    // MARK: - CRDT Merge & Reset

    @Test func mergedTakesMonotonicMaxAndHonorsNewerReset() {
        let earlier = Date(timeIntervalSince1970: 1_700_000_000)
        let later = Date(timeIntervalSince1970: 1_750_000_000)

        let deviceA = UsageStats(
            scrolledPoints: 5000,
            storiesRead: 25,
            upvotesGiven: 40,
            deepestThreadDepth: 8,
            firstUsedAt: later,
            lastActiveDay: "2026-04-02",
            currentStreakDays: 4,
            longestStreakDays: 6,
            totalActiveDays: 10
        )
        let deviceB = UsageStats(
            scrolledPoints: 12000,
            storiesRead: 50,
            upvotesGiven: 15,
            deepestThreadDepth: 11,
            firstUsedAt: earlier,
            lastActiveDay: "2026-04-05",
            currentStreakDays: 7,
            longestStreakDays: 7,
            totalActiveDays: 12
        )

        let merged = UsageStats.merged(deviceA, deviceB)
        #expect(merged.scrolledPoints == 12000)
        #expect(merged.storiesRead == 50)
        #expect(merged.upvotesGiven == 40)
        #expect(merged.deepestThreadDepth == 11)
        #expect(merged.firstUsedAt == earlier)
        #expect(merged.lastActiveDay == "2026-04-05")
        #expect(merged.currentStreakDays == 7)
        #expect(merged.longestStreakDays == 7)
        #expect(merged.totalActiveDays == 12)

        // Newer reset wins over older populated stats regardless of argument order
        let reset = UsageStats(firstUsedAt: later, resetAt: later)
        #expect(UsageStats.merged(deviceA, reset) == reset)
        #expect(UsageStats.merged(reset, deviceB) == reset)
    }

    // MARK: - SQLite Persistence & Backup Bundle

    @Test func sqliteUsageStatsPersistenceAndBackupRoundTrip() async throws {
        let store = try SQLiteStore(path: ":memory:")
        #expect(await store.loadSavedUsageStatsRecord() == nil)
        #expect(await store.loadUsageStats().hasAnyActivity == false)

        let savedAt = Date(timeIntervalSince1970: 1_760_000_000.5)
        let stats = UsageStats(
            scrolledPoints: 42000,
            storiesRead: 33,
            articlesOpened: 19,
            threadsOpened: 27,
            commentsCollapsed: 88,
            commentsSkippedByCollapse: 240,
            upvotesGiven: 14,
            commentsPosted: 3,
            storiesSubmitted: 1,
            bookmarksSaved: 9,
            searchesRun: 11,
            storiesHidden: 4,
            deepestThreadDepth: 9,
            largestThreadComments: 412,
            feedRefreshes: 21,
            sessionsCount: 8,
            lateNightSessions: 2,
            firstUsedAt: Date(timeIntervalSince1970: 1_750_000_000),
            lastActiveDay: "2026-04-05",
            currentStreakDays: 3,
            longestStreakDays: 5,
            totalActiveDays: 7
        )
        try await store.saveUsageStats(stats, updatedAt: savedAt)

        let record = try #require(await store.loadSavedUsageStatsRecord())
        #expect(record.stats == stats)
        #expect(abs(record.updatedAt.timeIntervalSince1970 - savedAt.timeIntervalSince1970) < 0.001)

        // Export and re-parse backup bundle
        let backupData = try await store.exportBackupJSON()
        let parsedBundle = try SQLiteStore.parseImportBundle(backupData)
        #expect(parsedBundle.usageStats == stats)

        // Existing parseImportJSON signature still works
        let legacyParsed = try SQLiteStore.parseImportJSON(backupData)
        #expect(legacyParsed.settings != nil)
    }

    // MARK: - CloudUsageStatsSync

    @Test func cloudUsageStatsSyncRoundTripAndResolution() throws {
        let backing = MockCloudKeyValueBacking()
        let sync = CloudUsageStatsSync(backing: backing)

        let statsA = UsageStats(
            scrolledPoints: 10000,
            storiesRead: 12,
            upvotesGiven: 5,
            firstUsedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let timestamp = Date(timeIntervalSince1970: 1_760_000_000)
        #expect(sync.push(statsA, updatedAt: timestamp) == true)

        let pulled = try #require(sync.pull())
        #expect(pulled.version == 1)
        #expect(pulled.updatedAt == timestamp)
        #expect(pulled.stats == statsA)

        // Resolution cases
        #expect(CloudUsageStatsSync.resolve(local: nil, cloud: nil) == .upToDate)
        #expect(
            CloudUsageStatsSync.resolve(local: nil, cloud: statsA)
                == .applyMerged(statsA, shouldPushToCloud: false)
        )
        #expect(CloudUsageStatsSync.resolve(local: statsA, cloud: nil) == .pushLocal(statsA))
        #expect(CloudUsageStatsSync.resolve(local: statsA, cloud: statsA) == .upToDate)

        // Diverged devices produce merged stats with shouldPushToCloud = true
        let statsB = UsageStats(
            scrolledPoints: 5000,
            storiesRead: 20,
            upvotesGiven: 2,
            firstUsedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let resolution = CloudUsageStatsSync.resolve(local: statsA, cloud: statsB)
        let expectedMerged = UsageStats.merged(statsA, statsB)
        #expect(resolution == .applyMerged(expectedMerged, shouldPushToCloud: true))

        // Corrupt cloud payload returns nil safely
        backing.set(Data("corrupt".utf8), forKey: CloudUsageStatsSync.storageKey)
        #expect(sync.pull() == nil)
    }
}
