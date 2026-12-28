import AppIntents
import SwiftUI
import WidgetKit

/// "Now and Next" on the Home Screen, in three sizes. The snapshot is what the app last wrote (nil
/// before it has), `date` the moment iOS draws it for.
struct DayWidgetView: View {
    let snapshot: WidgetSnapshot?
    let date: Date
    let family: WidgetFamily

    var body: some View {
        if let snapshot {
            let shown = snapshot.shown(at: date)
            switch family {
            case .systemLarge: large(snapshot, now: shown.now)
            case .systemMedium: medium(snapshot, now: shown.now, next: shown.next)
            default: lead(now: shown.now, next: shown.next, size: 13.5)
            }
        } else {
            Text("Open Invictus to load your day.")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(CardInk.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The light behind it: the block on now, or low in the colour of the one to come.
    @ViewBuilder
    static func background(_ snapshot: WidgetSnapshot?, at date: Date, family: WidgetFamily) -> some View {
        let shown = snapshot?.shown(at: date)
        if family == .systemLarge || snapshot == nil {
            CardInk.card
        } else if let now = shown?.now {
            CardLight(light: now.light, level: 1.05)
        } else if let next = shown?.next, DayWidgetView.isToday(next, at: date) {
            CardLight(light: next.light, level: 0.7)
        } else {
            CardInk.card
        }
    }

    // MARK: - Small, and the left of medium

    @ViewBuilder
    private func lead(now: WidgetSnapshot.Item?, next: WidgetSnapshot.Item?, size: CGFloat) -> some View {
        if let now {
            let isOver = date >= now.end
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    CardTile(symbol: now.symbol ?? "calendar", light: now.light, size: 26)
                    if family == .systemMedium { caption(now.place ?? "Now") }
                    Spacer(minLength: 0)
                    if family == .systemSmall { caption(isOver ? "Time Is Up" : "to \(CardTime.clock(now.end))") } // in a sentence
                }
                title(now.title, size: size)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    CardClock(from: now.start, to: now.end, isOver: isOver, size: family == .systemMedium ? 29 : 25)
                    Spacer(minLength: 0)
                    WidgetTick(item: now, size: family == .systemMedium ? 40 : 36)
                }
            }
        } else if let next, DayWidgetView.isToday(next, at: date) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    CardTile(symbol: next.symbol ?? "calendar", light: next.light, size: 26)
                    Spacer(minLength: 0)
                    caption("at \(CardTime.clock(next.start))") // in a sentence
                }
                VStack(alignment: .leading, spacing: 1) {
                    title("Free Until", size: size)
                    title(next.title, size: size)
                }
                Spacer(minLength: 0)
                CardClock(from: date, to: next.start, size: family == .systemMedium ? 29 : 25)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                CardTile(symbol: "moon", light: nil, size: 26)
                title(knowsToday ? "Nothing More Today" : "Open Invictus to see your day.", size: size)
                Spacer(minLength: 0)
                if let next {
                    caption("\(DayWidgetView.dayName(next, at: date)) \(CardTime.clock(next.start))")
                    Text(next.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(CardInk.ink).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Medium

    private func medium(_ snapshot: WidgetSnapshot, now: WidgetSnapshot.Item?, next: WidgetSnapshot.Item?) -> some View {
        // With nothing on, the left side has the next one already.
        let all = snapshot.following(at: date, limit: now == nil ? 3 : 2)
        let rows = now == nil ? Array(all.dropFirst().prefix(2)) : all
        return HStack(spacing: 14) {
            lead(now: now, next: next, size: 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1)
            VStack(alignment: .leading, spacing: 10) {
                Text(now == nil ? "Then" : "Next").font(.system(size: 13, weight: .semibold)).foregroundStyle(CardInk.ink)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in sideRow(row) }
                if rows.isEmpty { caption(knowsToday ? "Nothing More Today" : "") }
                Spacer(minLength: 0)
            }
            .frame(width: 122, alignment: .leading)
        }
    }

    private func sideRow(_ row: WidgetSnapshot.Row) -> some View {
        HStack(spacing: 9) {
            Capsule().fill(row.item == nil ? CardInk.faint : CardInk.colour(row.item?.light, .main)).frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(CardTime.clock(row.start)).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(CardInk.muted)
                Text(row.item?.title ?? "Free").font(.system(size: 14, weight: .semibold)).foregroundStyle(CardInk.ink).lineLimit(1).minimumScaleFactor(0.85)
                if row.item == nil {
                    Text(CardTime.length(row.minutes)).font(.system(size: 12, weight: .medium)).foregroundStyle(CardInk.muted)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Large

    private func large(_ snapshot: WidgetSnapshot, now: WidgetSnapshot.Item?) -> some View {
        let left = snapshot.left(at: date)
        let rows = snapshot.following(at: date, limit: now == nil ? 4 : 3, showsFree: false)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(CardTime.text(WidgetDay.start(of: date), "EEEE d MMMM")).foregroundStyle(CardInk.ink)
                Spacer(minLength: 8)
                if knowsToday { Text(left.isEmpty ? "All Done" : "\(left.count) Left").foregroundStyle(CardInk.muted) }
            }
            .font(.system(size: 14, weight: .semibold))
            WidgetRuler(spans: snapshot.ruler ?? [], date: date)
            if let now { currentCard(now) }
            if rows.isEmpty && now == nil {
                title(knowsToday ? "Nothing More Today" : "Open Invictus to see your day.", size: 16)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                if let item = row.item { listRow(item, minutes: row.minutes) }
            }
            Spacer(minLength: 0)
        }
    }

    private func currentCard(_ item: WidgetSnapshot.Item) -> some View {
        let isOver = date >= item.end
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                title(item.title, size: 15, lines: 2)
                HStack(spacing: 4) {
                    Text(isOver ? "Time Is Up" : "\(item.place ?? "Now") to \(CardTime.clock(item.end)) ·") // in a sentence
                    CardClock(from: item.start, to: item.end, isOver: isOver, size: 13, colour: CardInk.soft)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(CardInk.soft)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            WidgetTick(item: item, size: 40)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background {
            CardLight(light: item.light, level: 1.2).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.08)) }
    }

    private func listRow(_ item: WidgetSnapshot.Item, minutes: Int) -> some View {
        HStack(spacing: 11) {
            CardTile(symbol: item.symbol ?? "calendar", light: item.light, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(CardInk.ink)
                Text([item.place, CardTime.length(minutes)].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(CardInk.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Text(CardTime.clock(item.start)).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(CardInk.ink)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Words

    private func title(_ text: String, size: CGFloat, lines: Int = 3) -> some View {
        Text(text).font(.system(size: size, weight: .semibold)).foregroundStyle(CardInk.ink).lineLimit(lines)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(CardInk.muted)
            .lineLimit(1).minimumScaleFactor(0.8)
    }

    private var knowsToday: Bool { snapshot?.knowsDay(of: date) ?? false }

    static func isToday(_ item: WidgetSnapshot.Item, at date: Date) -> Bool { WidgetDay.days(from: date, to: item.start) <= 0 }

    /// "Tomorrow", or the weekday of one further off.
    static func dayName(_ item: WidgetSnapshot.Item, at date: Date) -> String {
        WidgetDay.days(from: date, to: item.start) == 1 ? "Tomorrow" : CardTime.text(WidgetDay.start(of: item.start), "EEEE")
    }
}

/// Done, without opening the app. A tinted Home Screen paints everything in one colour, so there the
/// circle is only a veil and the tick stays readable.
struct WidgetTick: View {
    let item: WidgetSnapshot.Item
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        if let id = item.id {
            Button(intent: CardButtonIntent(.done, blockId: id)) {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(mode == .fullColor ? CardInk.button : Color.white)
                    .frame(width: size, height: size)
                    .background(Circle().fill(Color.white.opacity(mode == .fullColor ? 1 : 0.2)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.title) is done")
        }
    }
}

/// The day as a row of ticks, his blocks standing up in their colours and now in white.
struct WidgetRuler: View {
    let spans: [WidgetSnapshot.Span]
    let date: Date
    static let count = 56

    /// From the first block (or now) to the last one's end, eight hours at the least.
    static func range(_ spans: [WidgetSnapshot.Span], date: Date) -> (from: Date, step: TimeInterval) {
        let from = min(spans.map(\.start).min() ?? date, date)
        let to = max(spans.map(\.end).max() ?? date, date, from.addingTimeInterval(8 * 3600))
        return (from, to.timeIntervalSince(from) / TimeInterval(count))
    }

    var body: some View {
        let range = WidgetRuler.range(spans, date: date)
        HStack(spacing: 0) {
            ForEach(0..<WidgetRuler.count, id: \.self) { index in
                let start = range.from.addingTimeInterval(range.step * TimeInterval(index)), end = start.addingTimeInterval(range.step)
                let isNow = start <= date && date < end
                let span = spans.first { $0.start < end && $0.end > start }
                if index > 0 { Spacer(minLength: 0) }
                Capsule()
                    .fill(isNow ? Color.white : span.map { SharedColor.color(hex: $0.hex) } ?? Color.white.opacity(0.2))
                    .frame(width: isNow ? 3 : 2, height: isNow ? 26 : (span == nil ? 9 : 18))
            }
        }
        .frame(height: 26)
        .accessibilityHidden(true)
    }
}

/// The small ones around the clock on the Lock Screen: the line above it, a ring, and the next block.
struct GlanceView: View {
    let snapshot: WidgetSnapshot?
    let date: Date
    let family: WidgetFamily

    /// On a phone anyone can look at, medication is only what kind of block it is.
    static func title(_ item: WidgetSnapshot.Item) -> String {
        item.isPrivate == true ? (item.place ?? "Next Block") : item.title
    }

    var body: some View {
        let shown = snapshot?.shown(at: date)
        let next = shown?.next.flatMap { DayWidgetView.isToday($0, at: date) ? $0 : nil }
        switch family {
        case .accessoryInline: inline(now: shown?.now, next: next)
        case .accessoryCircular: ring(now: shown?.now, next: next)
        default: lines(now: shown?.now, next: next)
        }
    }

    @ViewBuilder
    private func inline(now: WidgetSnapshot.Item?, next: WidgetSnapshot.Item?) -> some View {
        if let now {
            Text("Until \(CardTime.clock(now.end)), \(GlanceView.title(now))")
        } else if let next {
            Text("\(CardTime.clock(next.start)) \(GlanceView.title(next))")
        } else {
            Text(emptyWords)
        }
    }

    @ViewBuilder
    private func ring(now: WidgetSnapshot.Item?, next: WidgetSnapshot.Item?) -> some View {
        if let now, date < now.end {
            ProgressView(timerInterval: now.start...now.end, countsDown: true) { EmptyView() } currentValueLabel: {
                Image(systemName: symbol(now)).font(.system(size: 20, weight: .semibold))
            }
            .progressViewStyle(.circular)
            .accessibilityLabel(GlanceView.title(now))
        } else if let item = now ?? next {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: symbol(item)).font(.system(size: 17, weight: .semibold))
                    Text(CardTime.clock(now == nil ? item.start : item.end)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "moon").font(.system(size: 22, weight: .semibold))
            }
            .accessibilityLabel(emptyWords)
        }
    }

    private func lines(now: WidgetSnapshot.Item?, next: WidgetSnapshot.Item?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let now {
                Text("Until \(CardTime.clock(now.end))").font(.system(size: 14, weight: .semibold)).opacity(0.8)
                Text(GlanceView.title(now)).font(.system(size: 16, weight: .semibold)).widgetAccentable()
                Text(next.map { "\(CardTime.clock($0.start)) \(GlanceView.title($0))" } ?? "Nothing After It")
                    .font(.system(size: 14, weight: .medium)).opacity(0.8)
            } else if let next {
                Text("Next at \(CardTime.clock(next.start))").font(.system(size: 14, weight: .semibold)).opacity(0.8)
                Text(GlanceView.title(next)).font(.system(size: 16, weight: .semibold)).widgetAccentable()
                HStack(spacing: 4) {
                    Text("Free For")
                    Text(timerInterval: min(date, next.start)...next.start, countsDown: true).monospacedDigit()
                }
                .font(.system(size: 14, weight: .medium)).opacity(0.8)
            } else {
                Text(emptyWords).font(.system(size: 16, weight: .semibold)).lineLimit(2)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func symbol(_ item: WidgetSnapshot.Item) -> String {
        item.isPrivate == true ? "repeat" : (item.symbol ?? "calendar")
    }

    private var emptyWords: String { snapshot?.knowsDay(of: date) == true ? "Nothing More Today" : "Open Invictus" }
}
