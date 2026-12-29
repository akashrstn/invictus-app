import AppIntents
import SwiftUI
import WidgetKit

// The widgets he chose, and the four places of his first page. Some have one or two choices, set by
// holding the widget and tapping Edit Widget.

protocol HomeOptions: WidgetConfigurationIntent {
    var widget: HomeWidget { get }
    /// Set for a place of his first page, which changes with the day.
    static var place: HomePlace? { get }
}

struct BatteryOptions: HomeOptions {
    static let title: LocalizedStringResource = "Focus Battery"
    @Parameter(title: "Hours of Focus a Day", default: 4, inclusiveRange: (1, 10))
    var hours: Int
    var widget: HomeWidget { .battery(hours: hours) }
}

struct LeaveOptions: HomeOptions {
    static let title: LocalizedStringResource = "Leave By"
    @Parameter(title: "Minutes to Get There", default: 30, inclusiveRange: (5, 180))
    var travel: Int
    var widget: HomeWidget { .leave(travel: travel) }
}

struct ReadingOptions: HomeOptions {
    static let title: LocalizedStringResource = "Reading"
    /// Empty: the book he is in on his Reading cards.
    @Parameter(title: "Book", default: "")
    var book: String
    @Parameter(title: "Pages", default: 300, inclusiveRange: (1, 5000))
    var pages: Int
    var widget: HomeWidget { .reading(book: book, pages: pages) }
}

/// The last place of his first page: the way to a deadline, when to leave, and his book in the evening.
struct PlaceOptions: HomeOptions {
    static let title: LocalizedStringResource = "Home, Bottom"
    @Parameter(title: "Minutes to Get There", default: 30, inclusiveRange: (5, 180))
    var travel: Int
    var widget: HomeWidget { .leave(travel: travel) }
    static var place: HomePlace? { .bottom }
}

extension HomeOptions {
    static var place: HomePlace? { nil }
}

struct HomeEntry: TimelineEntry {
    let date: Date
    let widget: HomeWidget
    let snapshot: WidgetSnapshot?
    var book: ReadingLog.Book? = nil

    /// Invented, for the widget gallery.
    static func sample(_ widget: HomeWidget) -> HomeEntry {
        let now = Date(), today = WidgetDay.start(of: now)
        func item(_ title: String, _ from: Double, _ to: Double, _ area: String, _ step: String?) -> WidgetSnapshot.Item {
            WidgetSnapshot.Item(title: title, start: now.addingTimeInterval(from * 60), end: now.addingTimeInterval(to * 60), areaHex: "#1F606B",
                                firstStep: step, id: title, fixed: area == "neutral" ? true : nil, area: area)
        }
        let items = [item("Problem Sheet", 10, 70, "education", "Copy out question 3."), item("Lecture", 100, 160, "neutral", nil), item("Climbing", 200, 260, "adventures", nil)]
        var sample = WidgetSnapshot.make(items: items, at: now)
        sample.ruler = ["education", "neutral", "interests", "education", "adventures"].map { WidgetSnapshot.Span(start: now, end: now, hex: "#1F606B", done: true, area: $0) }
        sample.focus = [(-3, 130), (-2, 95), (-1, 170), (0, 75)].map { WidgetSnapshot.FocusDay(day: today.addingTimeInterval($0.0 * 86400), minutes: $0.1) }
        sample.goal = WidgetSnapshot.Goal(title: "Your Next Exam", due: today.addingTimeInterval(15 * 86400), done: 7, total: 20)
        sample.more = WidgetSnapshot.More(meals: [WidgetSnapshot.Meal(slot: "Dinner", at: now.addingTimeInterval(7200), name: "Pasta Bake", note: "To Cook")],
                                          gym: WidgetSnapshot.Gym(name: "Day A", day: today, first: "Pull-Up", sets: "2 × 8", others: 4), ideas: ["Rock Climbing"],
                                          lessons: [WidgetSnapshot.Lesson(name: "Social", step: "Pick a piece.")])
        var shown = widget
        if case .reading = widget { shown = .reading(book: "Your Book", pages: 476) }
        return HomeEntry(date: now, widget: shown, snapshot: sample, book: ReadingLog.Book(page: 212, began: now.addingTimeInterval(-14 * 86400)))
    }

    /// What stands there at `date`: the widget itself, or what its place on his first page holds then.
    static func at(_ date: Date, _ widget: HomeWidget, _ place: HomePlace?, _ snapshot: WidgetSnapshot?, _ log: ReadingLog) -> HomeEntry {
        let current = log.current
        var shown = widget, seen = snapshot
        if let place {
            var travel = 30
            if case .leave(let minutes) = widget { travel = minutes }
            shown = place.widget(snapshot, at: date, travel: travel, book: "", pages: 0)
            if WidgetDay.isEvening(date) { seen = snapshot?.withoutWork() }
        }
        guard case .reading(let name, let pages) = shown else { return HomeEntry(date: date, widget: shown, snapshot: seen) }
        // The page's book is the one set on the Reading widget, so it is set once.
        let title = !name.isEmpty ? name : (place == nil ? nil : current?.title) ?? snapshot?.more?.book ?? "My Book"
        let total = pages > 0 ? pages : current?.pages ?? 300
        return HomeEntry(date: date, widget: .reading(book: title, pages: total), snapshot: seen, book: log.books[title])
    }

    static func now(_ widget: HomeWidget, _ place: HomePlace? = nil) -> HomeEntry { at(Date(), widget, place, WidgetSnapshotStore.read(), ReadingLog.load()) }

    /// Minute by minute for an hour, then every five for three: the counts must be right when he looks.
    static func timeline(_ widget: HomeWidget, _ place: HomePlace? = nil) -> Timeline<HomeEntry> {
        let now = Date(), saved = WidgetSnapshotStore.read()
        var log = ReadingLog.load()
        let first = at(now, widget, place, saved, log)
        if place == nil, case .reading(let title, let pages) = first.widget, log.current != ReadingLog.Current(title: title, pages: pages) {
            log.current = ReadingLog.Current(title: title, pages: pages)
            try? log.save()
        }
        var moments = (saved?.changeDates(after: now) ?? []) + WidgetDay.turns(after: now)
        // On the whole minute, as the clock at the top of the phone.
        let minute = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        let everyMinute = (1...60).map { minute.addingTimeInterval(Double($0) * 60) }, everyFive = (1...36).map { minute.addingTimeInterval(Double($0) * 300) }
        switch (place, widget) {
        case (.top, _), (.bottom, _), (nil, .next), (nil, .leave): moments += everyMinute + everyFive
        case (.left, _), (.right, _), (nil, .free): moments += everyFive
        default: break
        }
        if let evening = WidgetDay.calendar.date(bySettingHour: 19, minute: 0, second: 0, of: WidgetDay.start(of: now)), evening > now { moments.append(evening) }
        moments += (saved?.more?.meals ?? []).map { $0.at.addingTimeInterval(2700) }.filter { $0 > now }
        let entries = [first] + Set(moments).sorted().map { at($0, widget, place, saved, log) }
        // The app reloads the timeline after each sync; this is a fallback.
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(60 * 60)))
    }
}

struct HomeProvider: TimelineProvider {
    let widget: HomeWidget
    var place: HomePlace? = nil

    func placeholder(in context: Context) -> HomeEntry { .sample(widget) }

    func getSnapshot(in context: Context, completion: @escaping (HomeEntry) -> Void) { completion(context.isPreview ? .sample(widget) : .now(widget, place)) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeEntry>) -> Void) { completion(HomeEntry.timeline(widget, place)) }
}

struct HomeOptionsProvider<Options: HomeOptions>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HomeEntry { .sample(Options().widget) }

    func snapshot(for options: Options, in context: Context) async -> HomeEntry { context.isPreview ? .sample(options.widget) : .now(options.widget, Options.place) }

    func timeline(for options: Options, in context: Context) async -> Timeline<HomeEntry> { HomeEntry.timeline(options.widget, Options.place) }
}

private struct HomeEntryView: View {
    let entry: HomeEntry

    var body: some View {
        let view = HomeWidgetView(kind: entry.widget, snapshot: entry.snapshot, book: entry.book, date: entry.date)
        view.containerBackground(for: .widget) { HomeWidgetBackground(view: view) }
            .widgetURL(entry.widget == .gym ? CardLink.gym.url : CardLink.timer.url)
    }
}

private func fixed(_ kind: String, _ widget: HomeWidget, _ name: String, _ about: String, place: HomePlace? = nil) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: HomeProvider(widget: widget, place: place)) { HomeEntryView(entry: $0) }
        .configurationDisplayName(name).description(about)
        .supportedFamilies([widget.isWide ? .systemMedium : .systemSmall]).contentMarginsDisabled()
}

struct NextUpWidget: Widget {
    var body: some WidgetConfiguration { fixed("NextUp", .next, "Next Up", "The next block, its first step, and one tap to start.") }
}

struct PetalsWidget: Widget {
    var body: some WidgetConfiguration { fixed("Petals", .petals, "Done Today", "A flower with a petal for each block you finish.") }
}

struct FreeAtWidget: Widget {
    var body: some WidgetConfiguration { fixed("FreeAt", .free, "Free At", "When you are free, and what is still before it.") }
}

struct FocusWeekWidget: Widget {
    var body: some WidgetConfiguration { fixed("FocusWeek", .week, "Focus This Week", "Your focus day by day, beside your usual day.") }
}

struct PathWidget: Widget {
    var body: some WidgetConfiguration { fixed("Path", .path, "The Way There", "The cards between you and your next deadline, one step each.") }
}

struct FocusBatteryWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "FocusBattery", intent: BatteryOptions.self, provider: HomeOptionsProvider<BatteryOptions>()) { HomeEntryView(entry: $0) }
            .configurationDisplayName("Focus Battery").description("How much of your focus for today is left, and what still fits.")
            .supportedFamilies([.systemSmall]).contentMarginsDisabled()
    }
}

struct LeaveByWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "LeaveBy", intent: LeaveOptions.self, provider: HomeOptionsProvider<LeaveOptions>()) { HomeEntryView(entry: $0) }
            .configurationDisplayName("Leave By").description("When to walk out of the door for the next thing with a fixed time.")
            .supportedFamilies([.systemMedium]).contentMarginsDisabled()
    }
}

struct ReadingWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Reading", intent: ReadingOptions.self, provider: HomeOptionsProvider<ReadingOptions>()) { HomeEntryView(entry: $0) }
            .configurationDisplayName("Reading").description("Count the pages of a book with a tap.")
            .supportedFamilies([.systemMedium]).contentMarginsDisabled()
    }
}

struct MealWidget: Widget {
    var body: some WidgetConfiguration { fixed("Meal", .meal, "Next Meal", "What you eat next, and when.") }
}

struct TomorrowWidget: Widget {
    var body: some WidgetConfiguration { fixed("Tomorrow", .tomorrow, "Tomorrow", "When tomorrow starts, and whose birthday it is.") }
}

struct GymWidget: Widget {
    var body: some WidgetConfiguration { fixed("Gym", .gym, "Gym", "Your next gym day and its first lift.") }
}

struct FreshWidget: Widget {
    var body: some WidgetConfiguration { fixed("Fresh", .fresh, "Something New", "One idea a day from your Adventures.") }
}

struct LearnWidget: Widget {
    var body: some WidgetConfiguration { fixed("Learn", .learn, "Learn", "One thing a day from your Learning cards.") }
}

struct HomeTopWidget: Widget {
    var body: some WidgetConfiguration { fixed("HomeTop", .next, "Home, Top", "The one thing to start. After 19:00, the evening.", place: .top) }
}

struct HomeLeftWidget: Widget {
    var body: some WidgetConfiguration { fixed("HomeLeft", .free, "Home, Left", "When you are free. After 19:00, tomorrow.", place: .left) }
}

struct HomeRightWidget: Widget {
    var body: some WidgetConfiguration { fixed("HomeRight", .meal, "Home, Right", "Your next meal, then what you did today.", place: .right) }
}

struct HomeBottomWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "HomeBottom", intent: PlaceOptions.self, provider: HomeOptionsProvider<PlaceOptions>()) { HomeEntryView(entry: $0) }
            .configurationDisplayName("Home, Bottom").description("Your next deadline, when to leave, and your book in the evening.")
            .supportedFamilies([.systemMedium]).contentMarginsDisabled()
    }
}

// A bundle takes ten widgets at most, so each of these is one of its lines.

struct HomePageWidgets: WidgetBundle {
    var body: some Widget {
        HomeTopWidget()
        HomeLeftWidget()
        HomeRightWidget()
        HomeBottomWidget()
        MealWidget()
        TomorrowWidget()
        GymWidget()
        FreshWidget()
        LearnWidget()
    }
}

struct HomeWidgets: WidgetBundle {
    var body: some Widget {
        NextUpWidget()
        FocusBatteryWidget()
        PetalsWidget()
        LeaveByWidget()
        PathWidget()
        FreeAtWidget()
        FocusWeekWidget()
        ReadingWidget()
    }
}
