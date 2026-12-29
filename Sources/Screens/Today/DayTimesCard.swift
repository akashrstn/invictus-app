import SwiftData
import SwiftUI

/// What the day times remember on this phone only.
enum DayTimesKeys {
    /// The day key whose morning card he has answered.
    static let morningAnswered = "dayTimes.morningAnswered"
    /// Blocks he chose to keep past bedtime (DayTimes.keepKey), one a line.
    static let kept = "dayTimes.kept"
}

extension ActionDraft.DayTimeField: Identifiable {
    var id: String { rawValue }
    var title: String { self == .wake ? "Wake Up" : "Sleep" }
    var symbol: String { self == .wake ? "sunrise" : "moon.stars" }
    /// For accessibility identifiers: "times.wake", "times.sleep".
    var key: String { self == .wake ? "wake" : "sleep" }
}

/// When he gets up and goes to bed on a day, each a tap away from changing. Two large tiles until he
/// has set one, then a single row (always one with `small`, on Today). Nothing on a server that does not know day times.
struct DayTimesCard: View {
    let day: String
    let now: Date
    private let small: Bool

    @Query private var rows: [DaySetting]
    @Query private var settings: [Setting]
    @State private var editing: ActionDraft.DayTimeField?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(day: String, now: Date = AppClock.now(), small: Bool = false) {
        self.day = day
        self.now = now
        self.small = small
    }

    var body: some View {
        let book = DayTimes(rows: rows, settings: settings)
        if book.isSupported {
            Group {
                if small || book.isSet(day) { compact(book) } else { full(book) }
            }
            .animation(Motion.state(reduceMotion), value: book)
            .modifier(EditsDayTime(day: day, now: now, book: book, editing: $editing))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("times.card")
        }
    }

    // MARK: - Not set yet

    private func full(_ book: DayTimes) -> some View {
        let palette = Tokens.Palette.for(scheme)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2))
            : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        return VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            layout {
                TimeTile(field: .wake, time: book.wake(day)) { editing = .wake }
                TimeTile(field: .sleep, time: book.sleep(day), date: book.earlyName(day)) { editing = .sleep }
            }
            // Both as tall as the taller: a bedtime past midnight has a line more.
            .fixedSize(horizontal: false, vertical: true)
            if let line = book.sleepLine(for: day, now: now) {
                Text(line)
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("times.line")
            }
        }
        .padding(Tokens.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: palette.paper3)
    }

    // MARK: - Set

    /// One row where it fits, else the line under the two times.
    private func compact(_ book: DayTimes) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Tokens.Space.s2) {
                pills(book)
                Spacer(minLength: Tokens.Space.s1)
                sleepLine(book).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                pills(book)
                sleepLine(book).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func pills(_ book: DayTimes) -> some View {
        TimePill(field: .wake, time: book.wake(day)) { editing = .wake }
        TimePill(field: .sleep, time: book.sleep(day), date: book.earlyName(day, short: true)) { editing = .sleep }
    }

    @ViewBuilder
    private func sleepLine(_ book: DayTimes) -> some View {
        if let line = book.sleepLine(for: day, now: now) {
            Text(line)
                .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                .foregroundStyle(Tokens.Palette.for(scheme).muted)
                .accessibilityIdentifier("times.line")
        }
    }
}

/// The time picker for whichever control was tapped, saving at once.
struct EditsDayTime: ViewModifier {
    let day: String
    let now: Date
    let book: DayTimes
    /// The day whose waking is set, when that is not `day`'s own; the sheet then offers both.
    var wakeDay: String? = nil
    @Binding var editing: ActionDraft.DayTimeField?
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.sheet(item: $editing) { field in
            DayTimeChoice(days: days(field), field: field, now: now, book: book) { time, day in
                editing = nil
                Haptics.play(.done)
                let name = field == .sleep ? DayTimes.earlyName(day: day, sleep: time, wake: book.wake(day))
                    : day == self.day ? nil : TodayView.weekday(dayKey: day)
                let line = (time.map { "\(field.title) Set to \($0)" } ?? "\(field.title) Back to the Usual Time") + (name.map { ", \($0)" } ?? "")
                model.setDayTimes([field: time], day: day, line: line)
            }
            .presentationDetents([.fraction(0.6), .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func days(_ field: ActionDraft.DayTimeField) -> [String] {
        guard field == .wake, let wakeDay, wakeDay != day else { return [day] }
        return [day, wakeDay]
    }
}

/// The time picker, and over it which day it is for when there are two; the later one comes first to hand.
private struct DayTimeChoice: View {
    let days: [String]
    let field: ActionDraft.DayTimeField
    let now: Date
    let book: DayTimes
    let onSet: (String?, String) -> Void
    @State private var day: String

    init(days: [String], field: ActionDraft.DayTimeField, now: Date, book: DayTimes, onSet: @escaping (String?, String) -> Void) {
        self.days = days
        self.field = field
        self.now = now
        self.book = book
        self.onSet = onSet
        _day = State(initialValue: days.last ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            if days.count > 1 {
                Picker("Day", selection: $day) {
                    ForEach(days, id: \.self) { Text(TodayView.weekday(dayKey: $0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Tokens.Space.s4)
                .padding(.top, Tokens.Space.s6)
                .accessibilityIdentifier("dayTime.day")
            }
            // Its wheels start at the day's own time.
            DayTimeSheet(day: day, field: field, now: now, book: book) { onSet($0, day) }
                .id(day)
        }
        .background(Tokens.Palette.for(scheme).paper.ignoresSafeArea())
    }

    @Environment(\.colorScheme) private var scheme
}

/// A large control: what it is, over the time.
private struct TimeTile: View {
    let field: ActionDraft.DayTimeField
    let time: String?
    /// The date it falls on, when that is not the day's own (a bedtime past midnight).
    var date: String? = nil
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Label(field.title, systemImage: field.symbol)
                    .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .subheadline)
                    .foregroundStyle(palette.muted)
                Text(time ?? "Set")
                    .scaledDisplay(Tokens.Text.xl)
                    .foregroundStyle(palette.ink)
                if let date {
                    Text(date)
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline)
                        .foregroundStyle(palette.muted)
                }
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s3)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                .fill(palette.ink.opacity(Tokens.Alpha.wash)))
            .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .modifier(TimeControlLabels(field: field, time: time, date: date))
    }
}

/// The same control on one line.
private struct TimePill: View {
    let field: ActionDraft.DayTimeField
    let time: String?
    /// The date it falls on, when that is not the day's own (a bedtime past midnight).
    var date: String? = nil
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: action) {
            HStack(spacing: Tokens.Space.s1 + 2) {
                Text(field.title)
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline)
                    .foregroundStyle(palette.muted)
                Text(time ?? "Set")
                    .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(palette.ink)
                if let date {
                    Text(date)
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline)
                        .foregroundStyle(palette.muted)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, Tokens.Space.s3)
            .frame(minHeight: Tokens.Size.target)
            .background(Capsule().fill(palette.ink.opacity(Tokens.Alpha.wash)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .modifier(TimeControlLabels(field: field, time: time, date: date))
    }
}

struct TimeControlLabels: ViewModifier {
    let field: ActionDraft.DayTimeField
    let time: String?
    var date: String? = nil

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(field.title)
            .accessibilityValue([time ?? "Not set", date].compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint("Changes the time")
            .accessibilityIdentifier("times.\(field.key)")
    }
}

/// A wheel for one of the day's times, in 5 minute steps, with what it does to the night under it.
struct DayTimeSheet: View {
    let day: String
    let field: ActionDraft.DayTimeField
    let now: Date
    let book: DayTimes
    /// The new time, or nil for the usual one.
    let onSet: (String?) -> Void

    @State private var hour: Int
    @State private var minute: Int
    @Environment(\.colorScheme) private var scheme

    private let hours: [Int]
    private let minutes: [Int]

    init(day: String, field: ActionDraft.DayTimeField, now: Date, book: DayTimes,
         onSet: @escaping (String?) -> Void) {
        self.day = day
        self.field = field
        self.now = now
        self.book = book
        self.onSet = onSet
        let current = DayTimes.minutes(field == .wake ? book.wake(day) : book.sleep(day))
            ?? (field == .wake ? 8 * 60 : 23 * 60)
        // A day starts at 04:00, so waking cannot be earlier. Bedtimes run through midnight, so 23
        // and 00 sit side by side, and there is no 12 to take for midnight. An hour from elsewhere
        // stays choosable.
        let evening = Array(18..<24) + Array(0..<5)
        hours = field == .wake ? Array(4..<24)
            : evening.contains(current / 60) ? evening
            : current / 60 < 12 ? evening + [current / 60] : [current / 60] + evening
        // A time from elsewhere may not be on a 5 minute mark; it stays choosable.
        minutes = Set(stride(from: 0, to: 60, by: DayTimes.step)).union([current % 60]).sorted()
        _hour = State(initialValue: field == .wake ? max(current / 60, 4) : current / 60)
        _minute = State(initialValue: current % 60)
    }

    private var time: String { DayTimes.text(hour * 60 + minute) }

    /// The day with the time on the wheel.
    private var preview: DayTimes {
        var next = book
        var times = next.saved[day] ?? DayTimes.Saved()
        if field == .wake { times.wake = time } else { times.sleep = time }
        next.saved[day] = times
        return next
    }

    private var savedTime: String? { field == .wake ? book.saved[day]?.wake : book.saved[day]?.sleep }
    private var usualTime: String? { field == .wake ? book.usualWake : book.usualSleep }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let next = preview
        let problem = DayTimes.problem(wake: next.wake(day), sleep: next.sleep(day))
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    Text(field.title)
                        .scaledDisplay(Tokens.Text.xl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.dayTime")
                    Text(TodayView.title(dayKey: day))
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.muted)
                }
                wheels
                // Under the bedtime wheel, the night that bedtime starts.
                Text(problem ?? (field == .sleep ? next.bedLine(day, now: now) : next.sleepLine(for: day, now: now)) ?? " ")
                    .scaledFont(Tokens.Text.md, relativeTo: .body, digits: true)
                    .foregroundStyle(problem == nil ? palette.muted : Tokens.warningText(scheme))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("dayTime.line")
                Button("\(field.title) at \(time)") { onSet(time) }
                    .buttonStyle(PillButtonStyle())
                    .disabled(problem != nil)
                    .accessibilityIdentifier("dayTime.set")
                if savedTime != nil, let usualTime {
                    Button("Use Usual Time, \(usualTime)") { onSet(nil) }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityIdentifier("dayTime.usual")
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(palette.paper.ignoresSafeArea())
    }

    /// Plain wheels rather than a date picker: SwiftUI's has no 5 minute steps, and a clock time with
    /// no date in it cannot drift with a time zone.
    private var wheels: some View {
        HStack(spacing: 0) {
            wheel("Hour", values: hours, selection: $hour)
            wheel("Minutes", values: minutes, selection: $minute)
        }
        .frame(height: 170)
    }

    private func wheel(_ title: String, values: [Int], selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(values, id: \.self) { value in
                Text(String(format: "%02d", value)).tag(value)
            }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityLabel(title)
        .accessibilityIdentifier("dayTime.\(title.lowercased())")
    }
}

/// The start of the day: is he up when he said, and when does he go to bed tonight. One tap when all
/// is as planned. Shows until noon on the clock's own day, until he answers or puts it away.
struct MorningTimesCard: View {
    let day: String
    let now: Date

    @Environment(AppModel.self) private var model
    @Query private var rows: [DaySetting]
    @Query private var settings: [Setting]
    @AppStorage(DayTimesKeys.morningAnswered) private var answered = ""
    @State private var editing: ActionDraft.DayTimeField?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(day: String, now: Date) {
        self.day = day
        self.now = now
    }

    var body: some View {
        let book = DayTimes(rows: rows, settings: settings)
        if book.isSupported, DayTimes.asksInMorning(day: day, now: now, answered: answered) {
            card(book)
                .modifier(EditsDayTime(day: day, now: now, book: book, editing: $editing))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("times.morning")
                .transition(.opacity)
        }
    }

    private func card(_ book: DayTimes) -> some View {
        let palette = Tokens.Palette.for(scheme)
        return VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            HStack(alignment: .top, spacing: Tokens.Space.s2) {
                Text(book.wake(day).map { "Up at \($0)?" } ?? "Are You Up?")
                    .scaledDisplay(Tokens.Text.xl)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button { answer() } label: {
                    Image(systemName: "xmark")
                        .scaledFont(14, weight: .semibold)
                        .foregroundStyle(palette.muted)
                        .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Not now")
                .accessibilityIdentifier("times.morning.close")
            }
            tonight(book, palette: palette)
            buttons(book)
        }
        .padding(Tokens.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: palette.paper3)
    }

    private func tonight(_ book: DayTimes, palette: Tokens.Palette) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.s2))
            : AnyLayout(HStackLayout(spacing: Tokens.Space.s3))
        let night = book.sleepMinutes(after: day).map { "\(DayTimes.lengthText($0)) of Sleep Tonight" }
        return layout {
            TimePill(field: .sleep, time: book.sleep(day), date: book.earlyName(day, short: true)) { editing = .sleep }
            if let night {
                Text(night)
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func buttons(_ book: DayTimes) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2))
            : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        return layout {
            if book.wake(day) != nil {
                Button("Yes") {
                    // The wake time is as planned already; the bedtime on the card is now his choice,
                    // which is what the reminder an hour before it goes by.
                    model.setDayTimes(bedtime(book), day: day)
                    answer()
                }
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("times.morning.yes")
            }
            Button("I'm Up Now") {
                let time = DayTimes.upNow(AppClock.now())
                var changes = bedtime(book)
                changes.updateValue(time, forKey: .wake)
                model.setDayTimes(changes, day: day, line: "Up at \(time)")
                answer()
            }
            .buttonStyle(PillButtonStyle(primary: book.wake(day) == nil))
            .accessibilityIdentifier("times.morning.now")
        }
    }

    private func bedtime(_ book: DayTimes) -> [ActionDraft.DayTimeField: String?] {
        guard let sleep = book.sleep(day) else { return [:] }
        return [.sleep: sleep]
    }

    private func answer() {
        Haptics.play(.done)
        withAnimation(Motion.state(reduceMotion)) { answered = day }
    }
}

/// The day's times on Today: the day as a ruler, with the morning question under it until he answers.
struct TodayTimes: View {
    let day: String
    let now: Date
    let spans: [DayRuler.Span]
    let left: Int
    @AppStorage(DayTimesKeys.morningAnswered) private var answered = ""

    init(day: String, now: Date, spans: [DayRuler.Span], left: Int) {
        self.day = day
        self.now = now
        self.spans = spans
        self.left = left
    }

    var body: some View {
        let asks = DayTimes.asksInMorning(day: day, now: now, answered: answered)
        VStack(spacing: Tokens.Space.s4) {
            DayRuler(day: day, now: now, spans: spans, left: left, quiet: asks)
            if asks { MorningTimesCard(day: day, now: now) }
        }
    }
}
