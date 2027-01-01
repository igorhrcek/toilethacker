import AppIntents
import SwiftUI
import WidgetKit

struct HNFeedTimelineEntry: TimelineEntry {
    let date: Date
    let feed: HNWidgetFeedOption
    let stories: [WidgetStory]
}

/// Pure `StaticConfiguration` `TimelineProvider` (zero `AppIntentConfiguration` / `LinkServices`
/// dependency), ensuring 100% reliable live timeline loading on both App Store and sideloaded builds.
struct HNFeedTimelineProvider: TimelineProvider {
    let feed: HNWidgetFeedOption

    func placeholder(in context: Context) -> HNFeedTimelineEntry {
        HNFeedTimelineEntry(
            date: Date(),
            feed: feed,
            stories: HNWidgetFetcher.cachedStories(for: feed) ?? WidgetStory.placeholders
        )
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (HNFeedTimelineEntry) -> Void) {
        if context.isPreview {
            let previewStories = HNWidgetFetcher.cachedStories(for: feed) ?? WidgetStory.placeholders
            completion(HNFeedTimelineEntry(date: Date(), feed: feed, stories: previewStories))
            return
        }
        let targetFeed = feed
        Task {
            let stories = await HNWidgetFetcher.fetchTopStories(for: targetFeed, count: 7)
            completion(HNFeedTimelineEntry(date: Date(), feed: targetFeed, stories: stories))
        }
    }

    func getTimeline(
        in context: Context,
        completion: @escaping @Sendable (Timeline<HNFeedTimelineEntry>) -> Void
    ) {
        let targetFeed = feed
        Task {
            let stories = await HNWidgetFetcher.fetchTopStories(for: targetFeed, count: 7)
            let now = Date()
            let entry = HNFeedTimelineEntry(date: now, feed: targetFeed, stories: stories)
            let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now)
                ?? now.addingTimeInterval(900)
            completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
        }
    }
}

struct HNFeedWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HNFeedTimelineEntry

    private var visibleCount: Int {
        switch family {
        case .systemMedium: 2
        case .systemLarge: 6
        default: 2
        }
    }

    private var accentColor: Color {
        Color(red: 1.0, green: 0.4, blue: 0.0)
    }

    var body: some View {
        let stories = Array(entry.stories.prefix(visibleCount))

        VStack(alignment: .leading, spacing: 0) {
            // Header: Feed name + generous interactive Refresh button
            HStack(alignment: .center) {
                Text(entry.feed.displayTitle)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(accentColor)

                Spacer()

                Button(intent: RefreshHNWidgetIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(accentColor)
                        .frame(width: 36, height: 24)
                        .background(
                            Capsule()
                                .fill(accentColor.opacity(0.14))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 4)

            // Individual clickable stories distributed evenly to fill the widget with zero dead bottom gap
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(stories.enumerated()), id: \.element.id) { index, story in
                    Link(destination: story.deepLinkURL) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(story.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            HStack(spacing: 8) {
                                Text(story.domain)
                                    .lineLimit(1)

                                HStack(spacing: 2) {
                                    Image(systemName: "arrow.up")
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text(compactCount(story.score))
                                        .monospacedDigit()
                                }

                                HStack(spacing: 2) {
                                    Image(systemName: "bubble.right")
                                        .font(.system(size: 9.5, weight: .medium))
                                    Text(compactCount(story.comments))
                                        .monospacedDigit()
                                }
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .padding(.vertical, 1.5)
                    }

                    if index < stories.count - 1 {
                        Divider()
                            .opacity(0.45)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func compactCount(_ value: Int) -> String {
        if value >= 1000 {
            return String(format: "%.1fk", Double(value) / 1000.0)
        }
        return "\(value)"
    }
}

@MainActor
private func makeFeedWidgetConfiguration(for feed: HNWidgetFeedOption) -> some WidgetConfiguration {
    StaticConfiguration(
        kind: feed.widgetKind,
        provider: HNFeedTimelineProvider(feed: feed)
    ) { entry in
        HNFeedWidgetView(entry: entry)
    }
    .configurationDisplayName(feed.galleryTitle)
    .description(feed.galleryDescription)
    .supportedFamilies([.systemMedium, .systemLarge])
}

struct HNTopStoriesWidget: Widget {
    var body: some WidgetConfiguration {
        makeFeedWidgetConfiguration(for: .top)
    }
}

struct HNBestStoriesWidget: Widget {
    var body: some WidgetConfiguration {
        makeFeedWidgetConfiguration(for: .best)
    }
}

struct HNNewStoriesWidget: Widget {
    var body: some WidgetConfiguration {
        makeFeedWidgetConfiguration(for: .new)
    }
}

struct HNAskWidget: Widget {
    var body: some WidgetConfiguration {
        makeFeedWidgetConfiguration(for: .ask)
    }
}

struct HNShowWidget: Widget {
    var body: some WidgetConfiguration {
        makeFeedWidgetConfiguration(for: .show)
    }
}

@main
struct ToiletHackerWidgetBundle: WidgetBundle {
    var body: some Widget {
        HNTopStoriesWidget()
        HNBestStoriesWidget()
        HNNewStoriesWidget()
        HNAskWidget()
        HNShowWidget()
    }
}
