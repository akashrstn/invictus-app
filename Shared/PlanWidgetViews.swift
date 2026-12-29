import AppIntents
import SwiftUI
import WidgetKit

/// The five widgets that count something: his focus this week, what is left of it today, when to
/// leave, the way to the next deadline, and a book.
enum PlanWidget: Equatable {
    case week
    case battery(hours: Int)
    case leave(travel: Int)
    case path
    case reading(book: String, pages: Int)
}

extension WidgetSnapshot {
    /// Minutes of focus done on one of his days (`day` is WidgetDay.start).
    struct FocusDay: Codable, Equatable {
        var day: Date
        var minutes: Int
    }

    /// The nearest deadline with cards in its part of the board.
    struct Goal: Codable, Equatable {
        var title: String
        /// WidgetDay.start of the day it is due.
        var due: Date
        var done: Int
        var total: Int
    }

    /// The minutes of Monday to Sunday of the week `date` is in.
    func focusWeek(at date: Date) -> [Int] {
        let today = WidgetDay.start(of: date)
        let weekday = (WidgetDay.calendar.component(.weekday, from: today) + 5) % 7
        return (0..<7).map { index in
            focus?.first { WidgetDay.calendar.dateComponents([.day], from: today, to: $0.day).day == index - weekday }?.minutes ?? 0
        }
    }

    func focusToday(at date: Date) -> Int {
        let today = WidgetDay.start(of: date)
        return focus?.first { $0.day == today }?.minutes ?? 0
    }

    /// The next block with a fixed time he can still leave for.
    func leaving(at date: Date, travel: Int) -> (item: Item, by: Date)? {
        left(at: date).first { $0.fixed == true && $0.start > date }
            .map { ($0, $0.start.addingTimeInterval(TimeInterval(-travel * 60))) }
    }
}

struct PlanWidgetView: View {
    let kind: PlanWidget
    let snapshot: WidgetSnapshot?
    var book: ReadingLog.Book? = nil
    let date: Date

    var body: some View {
        Group {
            if case .reading(let title, let pages) = kind {
                reading(title, pages: max(1, pages))
            } else if let snapshot {
                switch kind {
                case .week: week(snapshot)
                case .battery(let hours): battery(snapshot, hours: max(1, hours))
                case .leave(let travel): leave(snapshot, travel: travel)
                default: path(snapshot)
                }
            } else {
                words("Open Invictus to load your day.", size: 15, lines: 3)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    static func background(_ kind: PlanWidget) -> some View {
        switch kind {
        case .week: WidgetPicture.view("widget-week").overlay(LinearGradient(colors: [WidgetPicture.night.opacity(0.6), WidgetPicture.night.opacity(0.25)], startPoint: .leading, endPoint: .trailing))
        case .battery: WidgetPicture.view("widget-battery").overlay(WidgetPicture.sideShade).overlay(LinearGradient(colors: [.clear, WidgetPicture.night.opacity(0.9)], startPoint: UnitPoint(x: 0.5, y: 0.45), endPoint: .bottom))
        case .leave: WidgetPicture.view("widget-leave").overlay(LinearGradient(colors: [WidgetPicture.night.opacity(0.75), WidgetPicture.night.opacity(0.1)], startPoint: .leading, endPoint: UnitPoint(x: 0.75, y: 0.5)))
            .overlay(LinearGradient(colors: [.clear, WidgetPicture.night.opacity(0.85)], startPoint: .center, endPoint: .bottom))
            // The time in the corner stands on snow.
            .overlay(LinearGradient(colors: [WidgetPicture.night.opacity(0.7), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.4)))
        case .path: WidgetPicture.view("widget-path").overlay(LinearGradient(colors: [.black.opacity(0.35), .clear, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom))
            .overlay(EllipticalGradient(colors: [WidgetPicture.night.opacity(0.8), .clear], center: .bottomTrailing, startRadiusFraction: 0, endRadiusFraction: 0.5))
        case .reading: light("#7A0F86", "#3A0A63", "#0D0524", at: UnitPoint(x: 0, y: 0.5))
        }
    }

    private static func light(_ near: String, _ middle: String, _ far: String, at centre: UnitPoint) -> some View {
        EllipticalGradient(stops: [.init(color: SharedColor.color(hex: near), location: 0), .init(color: SharedColor.color(hex: middle), location: 0.45),
                                   .init(color: SharedColor.color(hex: far), location: 1)], center: centre, startRadiusFraction: 0, endRadiusFraction: 1.25)
    }

    // MARK: - Focus

    private func week(_ snapshot: WidgetSnapshot) -> some View {
        let days = snapshot.focusWeek(at: date)
        let today = (WidgetDay.calendar.component(.weekday, from: WidgetDay.start(of: date)) + 5) % 7
        return VStack(alignment: .leading, spacing: 2) {
            words("Focus This Week", size: 13).opacity(0.85)
            big(CardTime.length(days.reduce(0, +)), size: 26)
            Spacer(minLength: 6)
            WeekBars(minutes: days, today: today, colours: ["#8FF6EE", "#6A4BFF"])
        }
        .accessibilityElement(children: .combine)
    }

    private func battery(_ snapshot: WidgetSnapshot, hours: Int) -> some View {
        let left = max(0, hours * 60 - snapshot.focusToday(at: date)), share = Double(left) / Double(hours * 60)
        // His evening starts at 19:00: nothing here asks for work after that.
        let hour = WidgetDay.calendar.component(.hour, from: date), isEvening = hour >= 19 || hour < 4
        let colours = share > 0.3 ? ["#A64BFF", "#5CF0DC"] : ["#FF5CB0", "#B02BFF"]
        return VStack(alignment: .leading, spacing: 0) {
            words("Focus Battery", size: 13).opacity(0.85)
            big("\(Int((share * 100).rounded()))%", size: 38)
            Spacer(minLength: 4)
            GeometryReader { space in
                let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                ZStack(alignment: .leading) {
                    Color.white.opacity(0.13)
                    BatteryJuice().fill(LinearGradient(colors: colours.map { SharedColor.color(hex: $0) }, startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(share > 0 ? 14 : 0, space.size.width * share))
                    LinearGradient(colors: [.white.opacity(0.3), .clear], startPoint: .top, endPoint: .center)
                }
                .clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.28)))
            }
            .frame(height: 30)
            Spacer(minLength: 6)
            words(isEvening ? "The evening is yours." : left == 0 ? "Enough for today." : share > 0.7 ? "Do the hard one now." : "About \(left) minutes left.", size: 12)
                .opacity(0.9)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Leave By

    private func leave(_ snapshot: WidgetSnapshot, travel: Int) -> some View {
        let next = snapshot.leaving(at: date, travel: travel)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                words("Leave By", size: 14).opacity(0.85)
                Spacer(minLength: 8)
                if let next, next.by > date {
                    Text(timerInterval: date...next.by, countsDown: true)
                        .font(.system(size: 14, weight: .semibold)).monospacedDigit().multilineTextAlignment(.trailing)
                        .foregroundStyle(SharedColor.color(hex: "#7DF5E4"))
                } else if next != nil {
                    words("Go Now", size: 14).foregroundStyle(SharedColor.color(hex: "#FF7FC4"))
                }
            }
            big(next.map { CardTime.clock($0.by) } ?? "Nowhere to Be", size: next == nil ? 30 : 50)
                .shadow(color: SharedColor.color(hex: "#35E0C8").opacity(0.55), radius: 12)
            Spacer(minLength: 4)
            if let next {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "figure.walk").font(.system(size: 13, weight: .semibold))
                        words("\(travel) Min", size: 13)
                    }
                    .padding(.horizontal, 12).frame(height: 28)
                    .background(Capsule().fill(LinearGradient(colors: [SharedColor.color(hex: "#2FCFBE"), SharedColor.color(hex: "#7A5CFF")], startPoint: .leading, endPoint: .trailing)))
                    words(next.item.title, size: 14)
                    Spacer(minLength: 4)
                    words(CardTime.clock(next.item.start), size: 14).opacity(0.8)
                }
            } else {
                words("Nothing with a fixed time is left today.", size: 14).opacity(0.85)
            }
        }
    }

    // MARK: - The way to a deadline

    private func path(_ snapshot: WidgetSnapshot) -> some View {
        let goal = snapshot.goal.flatMap { WidgetDay.days(from: date, to: $0.due.addingTimeInterval(12 * 3600)) >= 0 ? $0 : nil }
        return ZStack(alignment: .topLeading) {
            if let goal { PathDots(done: goal.done, total: goal.total).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                words(goal?.title ?? "No Deadline Ahead", size: 20, lines: 2)
                words(goal.map(dueWords) ?? "The next one with cards shows here.", size: 14).opacity(0.85)
            }
            .shadow(color: .black.opacity(0.4), radius: 6)
            if let goal {
                VStack(alignment: .trailing, spacing: 0) {
                    big("\(goal.total - goal.done)", size: 44)
                    words(goal.total - goal.done == 1 ? "Card Left" : "Cards Left", size: 14).opacity(0.9)
                }
                .shadow(color: .black.opacity(0.4), radius: 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func dueWords(_ goal: WidgetSnapshot.Goal) -> String {
        // Noon, as the days of the widget turn at 04:00.
        switch WidgetDay.days(from: date, to: goal.due.addingTimeInterval(12 * 3600)) {
        case 0: return "Due Today"
        case 1: return "Due Tomorrow"
        case let days: return "Due in \(days) Days"
        }
    }

    // MARK: - A book

    private func reading(_ title: String, pages: Int) -> some View {
        let page = min(book?.page ?? 0, pages), share = Double(page) / Double(pages)
        return HStack(spacing: 15) {
            BookCover(title: title).frame(width: 78)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    big("\(page)", size: 34)
                    words("of \(pages)", size: 14).opacity(0.75) // in a sentence
                }
                GeometryReader { space in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.16))
                        Capsule().fill(LinearGradient(colors: [SharedColor.color(hex: "#FF5CC8"), SharedColor.color(hex: "#8E5BFF")], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(8, space.size.width * share))
                    }
                }
                .frame(height: 8)
                words(finish(pages: pages), size: 12).opacity(0.85).padding(.top, 7)
                Spacer(minLength: 6)
                HStack(spacing: 7) {
                    ForEach([10, 25, -5], id: \.self) { step in
                        Button(intent: ReadPagesIntent(book: title, pages: pages, step: step)) {
                            Text(step > 0 ? "+\(step)" : "−\(-step)").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(step > 0 ? CardInk.button : .white)
                                .frame(maxWidth: .infinity).frame(height: 34)
                                .background(Capsule().fill(step > 0 ? Color.white : Color.white.opacity(0.16)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(step > 0 ? "Read \(step) Pages" : "Take \(-step) Pages Back")
                    }
                }
            }
        }
    }

    private func finish(pages: Int) -> String {
        guard let book, book.page > 0 else { return "Tap when you have read some." }
        if book.page >= pages { return "Finished." }
        guard let day = book.finishDay(pages: pages, at: date) else { return "\(pages - book.page) pages to go." }
        return "Done by \(CardTime.text(day, "d MMMM")) at this pace."
    }

    private func big(_ text: String, size: CGFloat) -> some View {
        Text(text).font(.system(size: size, weight: .bold)).tracking(-size * 0.03).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            .contentTransition(.numericText())
    }

    private func words(_ text: String, size: CGFloat, lines: Int = 1) -> some View {
        Text(text).font(.system(size: size, weight: .semibold)).monospacedDigit().lineLimit(lines).minimumScaleFactor(0.8)
    }
}

/// A bar with the point of a sword.
private struct Blade: Shape {
    func path(in rect: CGRect) -> Path {
        let half = min(5, rect.width / 2), tip = min(9, rect.height * 0.6)
        return Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX + half, y: rect.minY + tip))
            path.addLine(to: CGPoint(x: rect.midX + half, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX - half, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX - half, y: rect.minY + tip))
            path.closeSubpath()
        }
    }
}

/// Seven blades, Monday first.
private struct WeekBars: View {
    let minutes: [Int]
    let today: Int
    let colours: [String]

    var body: some View {
        let top = Double(max(60, minutes.max() ?? 0))
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(0..<7, id: \.self) { index in
                VStack(spacing: 4) {
                    GeometryReader { space in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Blade()
                                .fill(minutes[index] == 0 ? AnyShapeStyle(Color.white.opacity(0.14))
                                      : AnyShapeStyle(LinearGradient(colors: colours.map { SharedColor.color(hex: $0) }, startPoint: .top, endPoint: .bottom)))
                                .frame(height: max(4, space.size.height * Double(minutes[index]) / top))
                        }
                    }
                    Text(String(Array("MTWTFSS")[index])).font(.system(size: 10, weight: .semibold)).opacity(index == today ? 1 : 0.55)
                }
                .opacity(index == today || minutes[index] == 0 ? 1 : 0.75)
            }
        }
    }
}

/// What is left, with a small wave at its end.
private struct BatteryJuice: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            let reach = min(5, rect.width / 3)
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: rect.maxX - reach, y: 0))
            path.addCurve(to: CGPoint(x: rect.maxX - reach, y: rect.maxY),
                          control1: CGPoint(x: rect.maxX + reach, y: rect.height * 0.35), control2: CGPoint(x: rect.maxX - reach * 3, y: rect.height * 0.65))
            path.addLine(to: CGPoint(x: 0, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

/// Footsteps up the snow to the summit of the picture: one dot for each card.
private struct PathDots: View {
    let done: Int
    let total: Int
    /// Along the picture, as parts of its width and height.
    private static let way: [(Double, Double)] = [(0.077, 0.974), (0.176, 0.932), (0.269, 0.864), (0.346, 0.785), (0.412, 0.712), (0.484, 0.665), (0.547, 0.613),
                                                  (0.580, 0.539), (0.569, 0.466), (0.582, 0.393), (0.607, 0.319), (0.632, 0.241), (0.646, 0.157), (0.643, 0.079)]

    static func point(_ share: Double) -> (Double, Double) {
        let x = min(1, max(0, share)) * Double(way.count - 1), index = min(way.count - 2, Int(x)), f = x - Double(index)
        func at(_ i: Int) -> (Double, Double) { way[min(way.count - 1, max(0, i))] }
        func curve(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
            let line = 2 * b + (c - a) * f, square = (2 * a - 5 * b + 4 * c - d) * f * f, cube = (3 * b - a - 3 * c + d) * f * f * f
            return 0.5 * (line + square + cube)
        }
        let (a, b, c, d) = (at(index - 1), at(index), at(index + 1), at(index + 2))
        return (curve(a.0, b.0, c.0, d.0), curve(a.1, b.1, c.1, d.1))
    }

    var body: some View {
        Canvas { context, size in
            // More than 24 cards: each dot stands for a few.
            let count = min(24, total), filled = total == 0 ? 0 : done * count / total
            for index in 0..<count {
                let share = (Double(index) + 0.5) / Double(count), (x, y) = PathDots.point(pow(share, 0.93)), scale = 1 - 0.42 * share
                func dot(_ radius: Double) -> Path {
                    Path(ellipseIn: CGRect(x: x * size.width - radius * scale, y: y * size.height - radius * scale, width: radius * scale * 2, height: radius * scale * 2))
                }
                if index < filled {
                    context.fill(dot(7), with: .color(.white))
                } else if index == filled {
                    let pink = SharedColor.color(hex: "#FF3D9A"), centre = CGPoint(x: x * size.width, y: y * size.height)
                    context.fill(dot(20), with: .radialGradient(Gradient(colors: [pink.opacity(0.85), pink.opacity(0)]), center: centre, startRadius: 0, endRadius: 20 * scale))
                    context.fill(dot(8.5), with: .color(pink))
                    context.stroke(dot(8.5), with: .color(.white), lineWidth: 2.2)
                } else {
                    context.fill(dot(5.2), with: .color(SharedColor.color(hex: "#12052E").opacity(0.42)))
                    context.stroke(dot(5.2), with: .color(.white), lineWidth: 1.6)
                }
            }
            // The summit he is heading for.
            let top = CGPoint(x: 0.643 * size.width, y: 0.068 * size.height)
            var star = Path()
            for index in 0..<8 {
                let angle = Double(index) * .pi / 4, reach = index % 2 == 1 ? 3.6 : index % 4 == 0 ? 17.0 : 11.0
                let corner = CGPoint(x: top.x + reach * sin(angle), y: top.y - reach * cos(angle))
                if index == 0 { star.move(to: corner) } else { star.addLine(to: corner) }
            }
            star.closeSubpath()
            context.fill(star, with: .color(.white))
        }
        .padding(-16) // over the picture's whole width
    }
}

private struct BookCover: View {
    let title: String

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(LinearGradient(colors: [SharedColor.color(hex: "#FF4FB8"), SharedColor.color(hex: "#7A2BFF"), SharedColor.color(hex: "#5A1FE0")], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(alignment: .leading) { LinearGradient(colors: [.black.opacity(0.35), .white.opacity(0.18), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 12) }
            .overlay(alignment: .bottomLeading) {
                Text(title).font(.system(size: 13, weight: .bold)).lineLimit(4).minimumScaleFactor(0.7).padding(.leading, 14).padding([.trailing, .bottom], 7)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 7, y: 4)
    }
}

// MARK: - Reading

/// The pages he taps in, by book, in the App Group folder. Only on this phone.
struct ReadingLog: Codable, Equatable {
    struct Book: Codable, Equatable {
        var page = 0
        /// The day he first tapped, and the page he had then.
        var began: Date?

        /// The day he finishes at the pace so far; nil on the first day.
        func finishDay(pages: Int, at date: Date) -> Date? {
            guard let began, page > 0 else { return nil }
            let days = WidgetDay.days(from: began, to: date) + 1
            guard days > 1 else { return nil }
            let left = Int((Double(pages - page) * Double(days) / Double(page)).rounded(.up))
            return WidgetDay.calendar.date(byAdding: .day, value: left, to: WidgetDay.start(of: date))
        }
    }

    var books: [String: Book] = [:]

    mutating func read(_ step: Int, of title: String, pages: Int, at date: Date) {
        var book = books[title] ?? Book()
        book.page = min(max(1, pages), max(0, book.page + step))
        if book.page == 0 { book.began = nil } else if book.began == nil { book.began = date }
        books[title] = book
    }

    static var url: URL? { AppGroup.folder?.appendingPathComponent("reading.json") }

    static func load() -> ReadingLog {
        url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(ReadingLog.self, from: $0) } ?? ReadingLog()
    }

    func save() throws {
        guard let url = ReadingLog.url else { return }
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

struct ReadPagesIntent: AppIntent {
    static let title: LocalizedStringResource = "Read Pages"
    static let isDiscoverable = false

    @Parameter(title: "Book")
    var book: String
    @Parameter(title: "Pages in the Book")
    var pages: Int
    @Parameter(title: "Pages Read")
    var step: Int

    init() {}

    init(book: String, pages: Int, step: Int) {
        self.book = book
        self.pages = pages
        self.step = step
    }

    func perform() async throws -> some IntentResult {
        var log = ReadingLog.load()
        log.read(step, of: book, pages: pages, at: Date())
        try log.save()
        return .result()
    }
}
