import WidgetKit
import SwiftUI

/// One moment of the widgets: the snapshot the app last wrote, or nil before it has.
struct NowEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

/// Reads the snapshot from the App Group and redraws when a block starts or ends.
struct NowProvider: TimelineProvider {
    /// Invented, for the widget gallery.
    static var sample: WidgetSnapshot {
        let now = Date()
        func item(_ title: String, _ place: String, _ symbol: String, _ from: Double, _ to: Double, _ light: [String]) -> WidgetSnapshot.Item {
            WidgetSnapshot.Item(title: title, start: now.addingTimeInterval(from * 60), end: now.addingTimeInterval(to * 60),
                                areaHex: light[1], firstStep: nil, place: place, symbol: symbol, light: light)
        }
        let blue = ["#0B2A8F", "#3FAFF3", "#8FF4FF", "#B098FA"], green = ["#03453F", "#08C6AB", "#A5FFE4", "#3FAFF3"]
        let items = [item("Read Chapter 2", "Study", "book", -20, 40, blue), item("Lunch", "Meal", "fork.knife", 100, 130, green),
                     item("Gym: Pull", "Gym", "dumbbell", 240, 300, green)]
        var sample = WidgetSnapshot.make(items: items, at: now)
        sample.done = 0
        sample.ruler = items.map { WidgetSnapshot.Span(start: $0.start, end: $0.end, hex: $0.areaHex) }
        return sample
    }

    func placeholder(in context: Context) -> NowEntry {
        NowEntry(date: Date(), snapshot: NowProvider.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowEntry) -> Void) {
        let saved = WidgetSnapshotStore.read()
        completion(NowEntry(date: Date(), snapshot: saved ?? (context.isPreview ? NowProvider.sample : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowEntry>) -> Void) {
        let now = Date()
        let saved = WidgetSnapshotStore.read()
        // At 04:00 "Tomorrow" stops being true, so the widget redraws then too.
        var changes = saved.map { $0.changeDates(after: now) + WidgetDay.turns(after: now) } ?? []
        // The day as a line or a bar has a mark for now, which moves by the quarter hour.
        if context.family != .systemSmall { changes += (1...48).map { now.addingTimeInterval(TimeInterval($0) * 900) } }
        let moments = [now] + Set(changes).sorted()
        let entries = moments.map { NowEntry(date: $0, snapshot: saved) }
        // The app reloads the timeline after each sync; this is a fallback.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

/// "Now and Next": the block he is in with its tick, and what follows.
struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Now", provider: NowProvider()) { entry in
            NowWidgetView(entry: entry)
        }
        .configurationDisplayName("Now and Next")
        .description("The block you are in, with its tick, and what comes after it.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct NowWidgetView: View {
    let entry: NowEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        DayWidgetView(snapshot: entry.snapshot, date: entry.date, family: family)
            .containerBackground(for: .widget) {
                DayWidgetView.background(entry.snapshot, at: entry.date, family: family)
            }
            // Its own colours are light on near-black, whatever the phone is set to.
            .environment(\.colorScheme, .dark)
            .widgetURL(CardLink.timer.url)
    }
}

/// The small ones around the clock on the Lock Screen.
struct GlanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Glance", provider: NowProvider()) { entry in
            GlanceWidgetView(entry: entry)
        }
        .configurationDisplayName("Now and Next")
        .description("The time left in this block, or when the next one starts.")
        .supportedFamilies([.accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

private struct GlanceWidgetView: View {
    let entry: NowEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        GlanceView(snapshot: entry.snapshot, date: entry.date, family: family)
            .containerBackground(.clear, for: .widget)
            .widgetURL(CardLink.timer.url)
    }
}

/// Today as one bar of colour.
struct StretchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Stretch", provider: NowProvider()) { VividEntryView(kind: .stretch, entry: $0) }
            .configurationDisplayName("Today, Stretched")
            .description("Your whole day as one bar that fills as it goes.")
            .supportedFamilies([.systemMedium])
    }
}

struct FreeAtWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FreeAt", provider: NowProvider()) { VividEntryView(kind: .freeAt, entry: $0) }
            .configurationDisplayName("Free At")
            .description("When your last block of the day ends.")
            .supportedFamilies([.systemMedium])
    }
}

struct NextUpWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextUp", provider: NowProvider()) { VividEntryView(kind: .nextUp, entry: $0) }
            .configurationDisplayName("Next Up")
            .description("Start the next block with one tap.")
            .supportedFamilies([.systemSmall])
    }
}

struct BloomWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Bloom", provider: NowProvider()) { VividEntryView(kind: .bloom, entry: $0) }
            .configurationDisplayName("Day Bloom")
            .description("A flower that opens as you finish your blocks.")
            .supportedFamilies([.systemSmall])
    }
}

private struct VividEntryView: View {
    let kind: VividWidget
    let entry: NowEntry

    var body: some View {
        VividWidgetView(kind: kind, snapshot: entry.snapshot, date: entry.date)
            .containerBackground(for: .widget) { VividWidgetView.background(kind, entry.snapshot) }
            .environment(\.colorScheme, .dark)
            .widgetURL(CardLink.timer.url)
    }
}
