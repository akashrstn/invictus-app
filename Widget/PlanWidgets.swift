import AppIntents
import SwiftUI
import WidgetKit

// The widgets that count something. Three have one or two choices, set by holding the widget and
// tapping Edit Widget.

protocol PlanOptions: WidgetConfigurationIntent {
    var widget: PlanWidget { get }
}

struct BatteryOptions: PlanOptions {
    static let title: LocalizedStringResource = "Focus Battery"
    @Parameter(title: "Hours of Focus a Day", default: 4, inclusiveRange: (1, 10))
    var hours: Int
    var widget: PlanWidget { .battery(hours: hours) }
}

struct LeaveOptions: PlanOptions {
    static let title: LocalizedStringResource = "Leave By"
    @Parameter(title: "Minutes to Get There", default: 30, inclusiveRange: (5, 180))
    var travel: Int
    var widget: PlanWidget { .leave(travel: travel) }
}

struct ReadingOptions: PlanOptions {
    static let title: LocalizedStringResource = "Reading"
    @Parameter(title: "Book", default: "My Book")
    var book: String
    @Parameter(title: "Pages", default: 300, inclusiveRange: (1, 5000))
    var pages: Int
    var widget: PlanWidget { .reading(book: book, pages: pages) }
}

struct PlanEntry: TimelineEntry {
    let date: Date
    let widget: PlanWidget
    let snapshot: WidgetSnapshot?
    var book: ReadingLog.Book? = nil
}

struct PlanProvider<Options: PlanOptions>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PlanEntry {
        PlanEntry(date: Date(), widget: Options().widget, snapshot: NowProvider.sample)
    }

    func snapshot(for options: Options, in context: Context) async -> PlanEntry {
        let entry = PlanEntry(date: Date(), widget: options.widget, snapshot: WidgetSnapshotStore.read() ?? (context.isPreview ? NowProvider.sample : nil))
        return withBook(entry)
    }

    func timeline(for options: Options, in context: Context) async -> Timeline<PlanEntry> {
        let now = Date(), saved = WidgetSnapshotStore.read()
        var changes = (saved?.changeDates(after: now) ?? []) + WidgetDay.turns(after: now)
        if case .leave(let travel) = options.widget {
            changes += (saved?.later ?? []).map { $0.start.addingTimeInterval(TimeInterval(-travel * 60)) }.filter { $0 > now }
        }
        if let evening = WidgetDay.calendar.date(bySettingHour: 19, minute: 0, second: 0, of: WidgetDay.start(of: now)), evening > now { changes.append(evening) }
        let entries = ([now] + Set(changes).sorted()).map { withBook(PlanEntry(date: $0, widget: options.widget, snapshot: saved)) }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60)))
    }

    private func withBook(_ entry: PlanEntry) -> PlanEntry {
        guard case .reading(let title, _) = entry.widget else { return entry }
        var entry = entry
        entry.book = ReadingLog.load().books[title]
        return entry
    }
}

private struct PlanEntryView: View {
    let entry: PlanEntry

    var body: some View {
        PlanWidgetView(kind: entry.widget, snapshot: entry.snapshot, book: entry.book, date: entry.date)
            .containerBackground(for: .widget) { PlanWidgetView.background(entry.widget) }
            .environment(\.colorScheme, .dark)
            .widgetURL(CardLink.timer.url)
    }
}

private struct PlanStaticView: View {
    let kind: PlanWidget
    let entry: NowEntry

    var body: some View { PlanEntryView(entry: PlanEntry(date: entry.date, widget: kind, snapshot: entry.snapshot)) }
}

struct FocusWeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FocusWeek", provider: NowProvider()) { PlanStaticView(kind: .week, entry: $0) }
            .configurationDisplayName("Focus This Week")
            .description("The study and application blocks you finished, day by day.")
            .supportedFamilies([.systemSmall])
    }
}

struct PathWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Path", provider: NowProvider()) { PlanStaticView(kind: .path, entry: $0) }
            .configurationDisplayName("Path to a Deadline")
            .description("The cards between you and your next deadline, as steps up a mountain.")
            .supportedFamilies([.systemLarge])
    }
}

struct FocusBatteryWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "FocusBattery", intent: BatteryOptions.self, provider: PlanProvider<BatteryOptions>()) { PlanEntryView(entry: $0) }
            .configurationDisplayName("Focus Battery")
            .description("How much of your focus for today is left.")
            .supportedFamilies([.systemSmall])
    }
}

struct LeaveByWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "LeaveBy", intent: LeaveOptions.self, provider: PlanProvider<LeaveOptions>()) { PlanEntryView(entry: $0) }
            .configurationDisplayName("Leave By")
            .description("When to go for the next thing with a fixed time.")
            .supportedFamilies([.systemMedium])
    }
}

struct ReadingWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Reading", intent: ReadingOptions.self, provider: PlanProvider<ReadingOptions>()) { PlanEntryView(entry: $0) }
            .configurationDisplayName("Reading")
            .description("Count the pages of a book with a tap.")
            .supportedFamilies([.systemMedium])
    }
}

/// A bundle takes ten widgets at most, so these are one of its lines.
struct PlanWidgets: WidgetBundle {
    var body: some Widget {
        FocusWeekWidget()
        FocusBatteryWidget()
        LeaveByWidget()
        PathWidget()
        ReadingWidget()
    }
}
