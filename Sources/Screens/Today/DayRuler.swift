import SwiftData
import SwiftUI

/// The day from getting up to going to bed as one row of ticks, each in the colour of what is on
/// then, with a tall one at now. Under it the two times it runs between, each a tap from changing.
struct DayRuler: View {
    struct Span: Equatable {
        let start: Date
        let end: Date
        let area: BlockArea
    }

    let day: String
    let now: Date
    let spans: [Span]
    let left: Int
    /// The morning question is open and has the times: here they only show.
    var quiet = false

    @Query private var rows: [DaySetting]
    @Query private var settings: [Setting]
    @State private var editing: ActionDraft.DayTimeField?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let ticks = 72

    var body: some View {
        let book = DayTimes(rows: rows, settings: settings)
        let from = book.wakeDate(day) ?? spans.first?.start
        let to = book.sleepDate(day) ?? spans.map(\.end).max()
        if let from, let to, to > from {
            VStack(spacing: Tokens.Space.s2) {
                strip(from: from, to: to)
                foot(book, from: from, to: to)
            }
            .modifier(EditsDayTime(day: day, now: now, book: book, wakeDay: DayTimes.wakeDay(on: day, now: now), editing: $editing))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("times.card")
        }
    }

    private func strip(from: Date, to: Date) -> some View {
        let palette = Tokens.Palette.for(scheme)
        let colours = DayRuler.areas(spans, from: from, to: to).map { area in
            area.map { $0 == .neutral ? palette.muted : $0.fill(palette) }
        }
        let share = now.timeIntervalSince(from) / to.timeIntervalSince(from)
        return Canvas { context, size in
            let step = size.width / CGFloat(DayRuler.ticks)
            for (index, colour) in colours.enumerated() {
                let gone = (Double(index) + 0.5) / Double(DayRuler.ticks) < share
                let height: CGFloat = colour == nil ? 12 : 18
                let tick = CGRect(x: step * CGFloat(index) + (step - 2) / 2, y: (size.height - height) / 2, width: 2, height: height)
                context.fill(Path(roundedRect: tick, cornerRadius: 1),
                             with: .color((colour ?? palette.muted.opacity(0.45)).opacity(gone ? 0.42 : 1)))
            }
            if (0...1).contains(share) {
                let line = CGRect(x: size.width * CGFloat(share) - 1.5, y: 0, width: 3, height: size.height)
                // A little air round it, so it stands clear of its neighbours.
                context.fill(Path(line.insetBy(dx: -2.5, dy: 0)), with: .color(palette.paper))
                context.fill(Path(roundedRect: line, cornerRadius: 1.5), with: .color(palette.ink))
            }
        }
        .frame(height: 28)
        .accessibilityHidden(true)
    }

    /// What is on at each tick; nil where nothing is.
    static func areas(_ spans: [Span], from: Date, to: Date) -> [BlockArea?] {
        let step = to.timeIntervalSince(from) / Double(ticks)
        return (0..<ticks).map { index in
            let start = from.addingTimeInterval(step * Double(index)), end = start.addingTimeInterval(step)
            // The one that fills most of the tick: a 5 minute routine still shows, a neighbour does not win.
            var best: (area: BlockArea, seconds: TimeInterval)?
            for span in spans {
                let shared = min(span.end, end).timeIntervalSince(max(span.start, start))
                if shared > 0, shared > (best?.seconds ?? 0) { best = (span.area, shared) }
            }
            return best?.area
        }
    }

    private func foot(_ book: DayTimes, from: Date, to: Date) -> some View {
        let palette = Tokens.Palette.for(scheme)
        let tappable = book.isSupported && !quiet
        // Tomorrow's from noon, with its weekday: the one a tap sets.
        let wakeDay = book.isSupported ? DayTimes.wakeDay(on: day, now: now) : day
        let wakeName = wakeDay == day ? nil : TodayView.weekday(dayKey: wakeDay)
        return HStack(spacing: Tokens.Space.s2) {
            time(.wake, "Up", book.wake(wakeDay) ?? (book.isSupported ? nil : TimelineLayout.clock(from)), date: wakeName,
                 shortDate: wakeName.map { String($0.prefix(3)) }, tappable: tappable, palette: palette)
            Spacer(minLength: 0)
            Text("\(Text("\(left)").foregroundStyle(palette.ink).fontWeight(.semibold)) Left")
                .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                .foregroundStyle(palette.muted)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(left)))
                .accessibilityLabel(left == 1 ? "1 block left" : "\(left) blocks left")
                .accessibilityIdentifier("today.summary")
            Spacer(minLength: 0)
            time(.sleep, "Sleep", book.sleep(day) ?? (book.isSupported ? nil : TimelineLayout.clock(to)), date: book.earlyName(day),
                 shortDate: book.earlyName(day, short: true), tappable: tappable, palette: palette)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder
    private func time(_ field: ActionDraft.DayTimeField, _ word: String, _ time: String?, date: String? = nil, shortDate: String? = nil, tappable: Bool,
                      palette: Tokens.Palette) -> some View {
        // "Sleep 00:30 Tue": from midnight it is no longer the day on the page.
        let after = shortDate.map { " \($0)" } ?? ""
        let label = Text("\(word) \(Text(time ?? "Not Set").foregroundStyle(palette.ink).fontWeight(.medium))\(after)")
            .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
            .foregroundStyle(palette.muted)
        if tappable {
            Button { editing = field } label: {
                label
                    .frame(minWidth: 64, minHeight: Tokens.Size.target, alignment: field == .wake ? .leading : .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .modifier(TimeControlLabels(field: field, time: time, date: date))
            // The touch area is taller than the words; the row is not.
            .padding(.vertical, -12)
        } else {
            label
        }
    }
}
