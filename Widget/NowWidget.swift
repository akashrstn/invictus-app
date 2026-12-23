import WidgetKit
import SwiftUI

/// One moment of the "Now" widget: the snapshot the app last wrote, or nil before it has.
struct NowEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

/// Reads the snapshot from the App Group and redraws when a block starts or ends.
struct NowProvider: TimelineProvider {
    /// Invented, for the widget gallery.
    static var sample: WidgetSnapshot {
        let now = Date()
        return WidgetSnapshot(
            current: WidgetSnapshot.Item(title: "Module A: read chapter 2", start: now.addingTimeInterval(-1200),
                                         end: now.addingTimeInterval(2400), areaHex: "#E3175B",
                                         firstStep: "Open the book at page 31"),
            next: WidgetSnapshot.Item(title: "Shift at Example Cafe", start: now.addingTimeInterval(3600),
                                      end: now.addingTimeInterval(7200), areaHex: "#A39B92", firstStep: nil),
            writtenAt: now)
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
        // At midnight "Tomorrow" stops being true, so the widget redraws then too.
        let changes = saved.map { $0.changeDates(after: now) + LondonDay.midnights(after: now) } ?? []
        let moments = [now] + Set(changes).sorted()
        let entries = moments.map { NowEntry(date: $0, snapshot: saved) }
        // The app reloads the timeline after each sync; this is a fallback.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

/// Calendar days in London. Apart from the view, whose members belong to the main actor: the
/// provider calls this from outside it.
private enum LondonDay {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }()

    /// The next two midnights: the phone never holds more than two days of blocks.
    static func midnights(after date: Date) -> [Date] {
        let today = calendar.startOfDay(for: date)
        return [1, 2].compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }
}

/// "Now": the current block in its area colour counting down, the next one small beside it.
struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Now", provider: NowProvider()) { entry in
            NowWidgetView(entry: entry)
        }
        .configurationDisplayName("Now")
        .description("The block you are in and the next one.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct NowWidgetView: View {
    let entry: NowEntry

    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    private var paper: Color { SharedColor.color(hex: scheme == .dark ? "#1B1918" : "#F9F9F8") }
    private var ink: Color { SharedColor.color(hex: scheme == .dark ? "#EFEBE6" : "#16161A") }
    private var muted: Color { SharedColor.color(hex: scheme == .dark ? "#A39B92" : "#64646C") }

    var body: some View {
        content
            .containerBackground(for: .widget) { paper }
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = entry.snapshot {
            let shown = snapshot.shown(at: entry.date)
            if family == .systemMedium {
                HStack(spacing: 10) {
                    nowCard(shown.now)
                    nextColumn(shown.next)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    nowCard(shown.now)
                    if let next = shown.next {
                        Text("\(dayLabel(next) ?? "Next") \(NowWidgetView.clock(next.start)) \(next.title)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                    }
                }
            }
        } else {
            Text("Open Invictus to load your day")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The block on now, filled with its area colour; "Nothing on now" when between blocks.
    @ViewBuilder
    private func nowCard(_ item: WidgetSnapshot.Item?) -> some View {
        if let item {
            let textColour = SharedColor.ink(onHex: item.areaHex)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(2)
                Spacer(minLength: 0)
                Text(timerInterval: min(item.start, item.end)...item.end, countsDown: true)
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("left, until \(NowWidgetView.clock(item.end))")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(textColour)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(SharedColor.color(hex: item.areaHex)))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing on now")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ink)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func nextColumn(_ item: WidgetSnapshot.Item?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Next")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(muted)
            if let item {
                HStack(spacing: 6) {
                    Circle()
                        .fill(SharedColor.color(hex: item.areaHex))
                        .frame(width: 8, height: 8)
                    Text([dayLabel(item), NowWidgetView.clock(item.start)].compactMap { $0 }.joined(separator: " "))
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .foregroundStyle(muted)
                }
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ink)
                    .lineLimit(3)
                if let step = item.firstStep, !step.isEmpty {
                    Text(step)
                        .font(.system(size: 12))
                        .foregroundStyle(muted)
                        .lineLimit(2)
                }
            } else {
                Text(knowsToday ? "Nothing more today" : "Open Invictus to see your day")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ink)
            }
            Spacer(minLength: 0)
        }
    }

    /// Nil for a block later today, "Tomorrow", or the weekday for one further off.
    private func dayLabel(_ item: WidgetSnapshot.Item) -> String? {
        let calendar = LondonDay.calendar
        let today = calendar.startOfDay(for: entry.date)
        let day = calendar.startOfDay(for: item.start)
        let days = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        if days <= 0 { return nil }
        return days == 1 ? "Tomorrow" : NowWidgetView.text(item.start, format: "EEE")
    }

    /// The snapshot was written today, or holds a block of today.
    private var knowsToday: Bool {
        guard let snapshot = entry.snapshot else { return false }
        let moments = [snapshot.writtenAt] + (snapshot.later ?? []).map { $0.start }
        return moments.contains { LondonDay.calendar.isDate($0, inSameDayAs: entry.date) }
    }

    /// "08:00" in London time, as the app shows it.
    static func clock(_ date: Date) -> String {
        text(date, format: "HH:mm")
    }

    private static func text(_ date: Date, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}
