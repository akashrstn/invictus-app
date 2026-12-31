import SwiftUI

/// What birthdays and other special days look like: a colour each, the same in both apps.
enum SpecialDays {
    static let amber = Color(hex: "#FFB35C")
    static let colours: [Color] = [amber, Color(hex: "#A585FA"), Tokens.Area.free, Tokens.Area.adventures, Tokens.Area.education,
                                   Color(hex: "#FF8F9F")]

    static func colour(_ special: SpecialDay) -> Color { colours[special.colour % colours.count] }
}

/// The year as a ring with a dot for everyone, who is next in the middle, and below it everyone by month.
struct SpecialDaysPage: View {
    let planner: PlannerStore
    var today = DayKey.dateKey(for: AppClock.now())

    @Environment(AppModel.self) private var model
    @State private var chosen: String?
    @State private var event: EventDraft?

    var body: some View {
        let days = planner.rows.specialDays(from: today)
        PlanPage(title: "Special Days", id: "screen.specialDays") {
            RoundButton(symbol: "plus", label: "Add a Birthday", id: "special.add") { event = EventDraft(day: today, kind: .birthday) }
        } content: {
            if days.isEmpty {
                EmptyLine(text: "No birthdays yet. Add one with the plus above.", id: "special.empty")
            } else {
                YearRing(days: days, today: today, chosen: $chosen)
            }
            ForEach(SpecialDaysPage.months(days)) { month in
                VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                    GroupHeading(text: month.title)
                    RowGroup(items: month.days, divider: Tokens.Space.s4 + 44 + Tokens.Space.s3) { special in
                        SpecialDayRow(special: special) { event = EventDraft(special.event, on: special.next) }
                    }
                }
            }
        }
        .sheet(item: $event) { draft in
            EventForm(draft: draft)
                .environment(model)
                .presentationDragIndicator(.visible)
        }
    }

    struct Month: Identifiable {
        let title: String
        let id: String
        var days: [SpecialDay]
    }

    /// In the order they come: this month first, and next year's January after December.
    static func months(_ days: [SpecialDay]) -> [Month] {
        days.reduce(into: []) { months, special in
            let key = String(special.next.prefix(7))
            if months.last?.id != key {
                let name = CalendarDay(special.next).map { MonthGrid.title($0) } ?? key
                months.append(Month(title: String(name.prefix { $0 != " " }), id: key, days: []))
            }
            months[months.count - 1].days.append(special)
        }
    }
}

struct SpecialDayRow: View {
    let special: SpecialDay
    let onOpen: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: onOpen) {
            HStack(spacing: Tokens.Space.s3) {
                Initials(special: special, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(special.name)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                    Text(PlannerWords.day(special.next, today: special.next))
                        .scaledFont(Tokens.Text.sm, digits: true)
                        .foregroundStyle(palette.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Tokens.Space.s2)
                Text(special.awayText)
                    .scaledFont(Tokens.Text.sm, digits: true)
                    .foregroundStyle(palette.muted)
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("special.\(special.id)")
    }
}

/// Their initials on their colour, or a star for a day that is not one person's.
struct Initials: View {
    let special: SpecialDay
    let size: CGFloat
    /// On the amber card it is a lighter patch of it.
    var onCard = false

    var body: some View {
        Group {
            if special.initials.isEmpty {
                Image(systemName: "star").font(.system(size: size * 0.42, weight: .semibold))
            } else {
                Text(special.initials).font(.system(size: size * 0.36, weight: .semibold))
            }
        }
        .foregroundStyle(Tokens.OnChip.dark)
        .frame(width: size, height: size)
        .background(Circle().fill(onCard ? Color.white.opacity(0.4) : SpecialDays.colour(special)))
        .accessibilityHidden(true)
    }
}

/// Twelve months round a ring, January from the top. A press takes the nearest dot.
struct YearRing: View {
    let days: [SpecialDay]
    let today: String
    /// Nil: whoever is next.
    @Binding var chosen: String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let line: CGFloat = 13
    private static let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func angle(_ share: Double) -> Angle { .degrees(share * 360 - 90) }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let shown = days.first { $0.id == chosen } ?? days.first
        let places = SpecialDay.spread(days.map(\.share))
        GeometryReader { area in
            let size = min(area.size.width, area.size.height)
            let middle = CGPoint(x: area.size.width / 2, y: size / 2)
            let radius = size / 2 - 40
            ZStack {
                ring(palette, radius: radius)
                ForEach(0..<12, id: \.self) { month in
                    Text(YearRing.names[month])
                        .font(.system(size: 13))
                        .foregroundStyle(palette.muted)
                        .position(YearRing.spot(YearRing.monthShare(month, day: 16), radius: radius + 27, middle: middle))
                }
                Capsule()
                    .fill(palette.ink)
                    .frame(width: 28, height: 3.5)
                    .rotationEffect(YearRing.angle(SpecialDay.share(of: today)))
                    .position(YearRing.spot(SpecialDay.share(of: today), radius: radius, middle: middle))
                ForEach(Array(days.enumerated()), id: \.element.id) { pair in
                    let isShown = pair.element.id == shown?.id
                    let colour = SpecialDays.colour(pair.element)
                    Circle()
                        .fill(colour)
                        .frame(width: isShown ? 22 : 15, height: isShown ? 22 : 15)
                        .background(Circle().fill(colour.opacity(isShown ? 0.28 : 0)).frame(width: 34, height: 34))
                        .position(YearRing.spot(places[pair.offset], radius: radius, middle: middle))
                        .zIndex(isShown ? 1 : 0)
                }
                if let shown { center(shown, palette: palette, width: (radius - 22) * 2).position(middle) }
            }
            .contentShape(Circle())
            .onTapGesture { point in
                if let id = YearRing.nearest(point, middle: middle, radius: radius, places: places).map({ days[$0].id }), id != chosen {
                    Haptics.play(.drop)
                    withAnimation(Motion.settle(reduceMotion)) { chosen = id }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 380)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shown.map { "\($0.event.title), \(PlannerWords.day($0.next, today: today)), \($0.awayText)" } ?? "")
        .accessibilityIdentifier("special.ring")
        .accessibilityAdjustableAction { direction in
            let at = days.firstIndex { $0.id == shown?.id } ?? 0
            let next = at + (direction == .increment ? 1 : -1)
            if days.indices.contains(next) { chosen = days[next].id }
        }
    }

    /// The months, a gap between each.
    private func ring(_ palette: Tokens.Palette, radius: CGFloat) -> some View {
        let gap = Double(YearRing.line + 5) / Double(max(radius, 1)) / (2 * Double.pi)
        return ZStack {
            ForEach(0..<12, id: \.self) { month in
                let from: Double = YearRing.monthShare(month, day: 1) + gap / 2
                let to: Double = (month == 11 ? 1 : YearRing.monthShare(month + 1, day: 1)) - gap / 2
                Circle()
                    .trim(from: from, to: to)
                    .stroke(palette.neutral, style: StrokeStyle(lineWidth: YearRing.line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: radius * 2, height: radius * 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func center(_ special: SpecialDay, palette: Tokens.Palette, width: CGFloat) -> some View {
        VStack(spacing: Tokens.Space.s1) {
            Initials(special: special, size: 54)
                .padding(.bottom, Tokens.Space.s1)
            Text(special.name)
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text(PlannerWords.day(special.next, today: today))
                .scaledFont(Tokens.Text.md, digits: true)
                .foregroundStyle(palette.muted)
            Text(special.awayText)
                .scaledFont(Tokens.Text.md, weight: .semibold, digits: true)
                .foregroundStyle(scheme == .dark ? SpecialDays.colour(special) : palette.ink)
        }
        .multilineTextAlignment(.center)
        // The ring keeps its size, so its middle stops growing before it is full.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(width: max(width, 0) * 0.86)
        .id(special.id)
        .transition(.opacity)
    }

    static func monthShare(_ month: Int, day: Int) -> Double {
        SpecialDay.share(of: CalendarDay(year: 2027, month: month + 1, day: day).key)
    }

    static func spot(_ share: Double, radius: CGFloat, middle: CGPoint) -> CGPoint {
        let angle = YearRing.angle(share).radians
        return CGPoint(x: middle.x + radius * CGFloat(cos(angle)), y: middle.y + radius * CGFloat(sin(angle)))
    }

    /// The dot nearest a press, by its place round the ring. A press in the middle or far from any is none.
    static func nearest(_ point: CGPoint, middle: CGPoint, radius: CGFloat, places: [Double]) -> Int? {
        let away = hypot(point.x - middle.x, point.y - middle.y)
        guard away > radius * 0.62 else { return nil }
        func distance(_ place: Double) -> CGFloat {
            let dot = spot(place, radius: radius, middle: middle)
            return hypot(point.x - dot.x, point.y - dot.y)
        }
        guard let best = places.indices.min(by: { distance(places[$0]) < distance(places[$1]) }), distance(places[best]) < 60 else { return nil }
        return best
    }
}

// MARK: - On the day

/// At the top of Today on a birthday: a card he swipes off, either way, once he has wished them.
struct WishCard: View {
    let special: SpecialDay
    let onOpen: () -> Void
    let onDone: () -> Void

    private var first: String { special.event.isBirthday ? String(special.name.prefix { $0 != " " }) + "'s Birthday" : special.name }

    var body: some View {
        SwipeCard(onRight: onDone, onLeft: onDone, radius: Tokens.Radius.card, away: .init(title: "Wished", symbol: "checkmark")) {
            Button {
                if !CardTouch.ignoresTaps { onOpen() }
            } label: {
                HStack(spacing: Tokens.Space.s3) {
                    Initials(special: special, size: 52, onCard: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(first)
                            .scaledFont(Tokens.Text.lg, weight: .semibold)
                        Text(special.event.isBirthday ? "Wish them today." : "It's today.")
                            .scaledFont(Tokens.Text.sm)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: special.event.isBirthday ? "gift" : "star")
                        .font(.system(size: 24, weight: .medium))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Tokens.OnChip.dark)
                .padding(Tokens.Space.s4)
                .frame(maxWidth: .infinity, minHeight: 88)
                .card(fill: SpecialDays.amber)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Wished", onDone)
            .accessibilityIdentifier("today.wish.\(special.id)")
        }
    }
}
