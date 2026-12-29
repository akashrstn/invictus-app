import AppIntents
import SwiftUI
import WidgetKit

/// The Home Screen widgets he chose on 29 Dec 2026. Each answers one question with one number, one
/// picture that is the data, and one sentence. Drawn 170 high and 170 or 364 wide.
enum HomeWidget: Equatable {
    case next, path, petals, free, week
    /// For his two pages: the evening, coming back, tomorrow, food, and what he does because he wants to.
    case rest, back, tomorrow, meal, gym, fresh, learn
    case battery(hours: Int)
    case leave(travel: Int)
    case reading(book: String, pages: Int)

    var isWide: Bool {
        switch self {
        case .next, .path, .leave, .reading, .rest, .back, .gym: true
        default: false
        }
    }
}

struct HomeWidgetView: View {
    let kind: HomeWidget
    let snapshot: WidgetSnapshot?
    var book: ReadingLog.Book? = nil
    let date: Date
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    private var p: WidgetInk { WidgetInk.set(scheme, tinted: mode != .fullColor) }
    private var width: Double { kind.isWide ? 364 : 170 }

    /// Fills the whole widget: the bundle turns the system's margins off.
    var body: some View {
        GeometryReader { space in
            Group {
                if case .reading(let title, let pages) = kind {
                    reading(title, pages: max(1, pages), space.size)
                } else if let snapshot, !needsToday || snapshot.knowsDay(of: date) {
                    switch kind {
                    case .next: next(snapshot, space.size)
                    case .path: path(snapshot, space.size)
                    case .petals: petals(snapshot, space.size)
                    case .free: free(snapshot, space.size)
                    case .week: week(snapshot, space.size)
                    case .battery(let hours): battery(snapshot, hours: max(1, hours), space.size)
                    case .leave(let travel): leave(snapshot, travel: travel, space.size)
                    case .rest: rest(snapshot, space.size)
                    case .back: back(snapshot, space.size)
                    case .tomorrow: tomorrow(snapshot, space.size)
                    case .meal: meal(snapshot, space.size)
                    case .gym: gym(snapshot, space.size)
                    case .fresh: fresh(snapshot, space.size)
                    case .learn: learn(snapshot, space.size)
                    case .reading: EmptyView()
                    }
                } else {
                    Text("Open Invictus to load your day.").font(.system(size: 16, weight: .semibold)).foregroundStyle(p.ink)
                        .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    /// Whether it says something about today only, and so must have seen today.
    private var needsToday: Bool {
        switch kind {
        case .next, .petals, .free, .battery, .leave: true
        default: false
        }
    }

    static func minutes(from date: Date, to later: Date) -> Int { Int((later.timeIntervalSince(date) / 60).rounded(.up)) }

    // MARK: - What do I start?

    @ViewBuilder
    private func next(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let shown = snapshot.shown(at: date), ink = p.onSolid
        if let block = shown.now ?? shown.next.flatMap({ DayWidgetView.isToday($0, at: date) ? $0 : nil }) {
            let isOn = block == shown.now, long = block.title.count > 22
            let place = ["Routine", "Fixed"].contains(block.place ?? "") ? nil : block.place
            let after = snapshot.left(at: date).first { $0 != block && $0.start >= block.start }
            let step = block.firstStep.flatMap { $0.isEmpty ? nil : $0 } ?? "\(CardTime.clock(block.start)) to \(CardTime.clock(block.end))"
            board(size) { context in
                context.box(20, 106, 324, 14, 7, ink.opacity(0.18))
                let bar = NextBar(block: block, after: after, isOn: isOn, date: date)
                context.box(20 + 324 * bar.from, 106, max(14, 324 * bar.width), 14, 7, ink)
            } words: { board in
                board.text([isOn ? "On Now" : "Next Up", place].compactMap { $0 }.joined(separator: ", "), 20, 32, 14, ink, width: 214)
                board.text(block.title, 20, long ? 54 : 66, long ? 18 : 29, ink, weight: .bold, width: 220, lines: long ? 2 : 1)
                board.text(step, 20, long ? 96 : 90, long ? 14.5 : 16, ink, width: 324)
                board.text(isOn ? (block.end > date ? "\(short(block.end)) Left" : "\(CardTime.short(HomeWidgetView.minutes(from: block.end, to: date))) Over")
                           : block.start > date ? "Starts in \(short(block.start))" : "Time to Start", 20, 146, 14, ink, width: 124)
                board.text(isOn ? "Until \(CardTime.clock(block.end))" : after.map { "\($0.title) at \(CardTime.clock($0.start))" } ?? "Then You Are Free",
                           344, 146, 14, ink, anchor: .trailing, width: 192)
                nextButton(block, isOn: isOn, board)
            }
        } else {
            board(size) { $0.moved(262, 40).mug(ink, inside: p.isTinted ? p.line : p.white) } words: { board in
                board.text("All Done", 20, 34, 14, ink, width: 200)
                board.text("Nothing Left", 20, 84, 30, ink, weight: .bold, width: 230)
                board.text("The rest of the day is yours.", 20, 114, 16, ink, width: 230)
            }
        }
    }

    @ViewBuilder
    private func nextButton(_ block: WidgetSnapshot.Item, isOn: Bool, _ board: Board) -> some View {
        let isDone = isOn && (block.started == true || block.starts == false)
        if let id = block.id, isDone || block.starts != false {
            let minutes = max(1, HomeWidgetView.minutes(from: block.start, to: block.end))
            Button(intent: CardButtonIntent(isDone ? .done : .start, blockId: id)) {
                pill(isDone ? "checkmark" : "play.fill", isDone ? "Done" : CardTime.short(minutes), board)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isDone ? "\(block.title) is done" : "Start \(block.title)")
            .offset(x: 246 * board.x, y: 18 * board.y)
        } else {
            board.text(CardTime.clock(block.start), 344, 38, 24, p.onSolid, weight: .bold, anchor: .trailing, width: 90)
        }
    }

    // MARK: - How much focus is left today?

    private func battery(_ snapshot: WidgetSnapshot, hours: Int, _ size: CGSize) -> some View {
        let left = max(0, hours * 60 - snapshot.focusToday(at: date)), evening = WidgetDay.isEvening(date)
        let fill = evening ? p.soft : p.solid(left <= 45 ? WidgetInk.lavender : WidgetInk.aqua)
        return board(size) { context in
            context.stroke(Path(roundedRect: CGRect(x: 17.5, y: 82, width: 126, height: 46), cornerRadius: 13, style: .continuous), with: .color(p.ink), lineWidth: 3)
            context.box(147, 97, 6, 16, 3, p.ink)
            let cell = (114 - 2 * Double(hours - 1)) / Double(hours)
            for index in 0..<hours {
                let x = 23.5 + Double(index) * (cell + 2), share = min(1, max(0, Double(left) / 60 - Double(index)))
                let shape = Path(roundedRect: CGRect(x: x, y: 88, width: cell, height: 34), cornerRadius: min(6, cell / 3), style: .continuous)
                context.fill(shape, with: .color(p.line))
                if share > 0 {
                    var inside = context
                    inside.clip(to: shape)
                    inside.fill(Path(CGRect(x: x, y: 88, width: cell * share, height: 34)), with: .color(fill))
                }
            }
        } words: { board in
            board.text(evening ? "Focus Battery" : "Focus Left", 16, 29, 14, p.ink, width: 138)
            board.text(evening ? "Resting" : CardTime.short(left), 16, 68, 34, p.ink, weight: .bold, width: 138)
            board.text(evening ? "The evening is yours." : left >= 180 ? "Do the hard one now." : left >= 90 ? "One long block fits." : left >= 30 ? "One short block fits." : "Enough for today.",
                       16, 152, 14, p.ink, width: 140)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - How is today going?

    /// A petal for each block done, in its board's colour. What was not done is never shown.
    @ViewBuilder
    private func petals(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let done = snapshot.doneToday(at: date)
        if done.isEmpty, WidgetDay.isEvening(date) {
            mug("Tonight", size)
        } else {
            board(size) { context in
                let leaf = p.solid(WidgetInk.aqua, veil: 0.35)
                context.line("M114 121C114 143 106 158 100 174", leaf, 5)
                context.fill("M108 153c-18-14-34-8-42 2 14 10 30 9 42-2z", leaf)
                let middle = context.moved(114, 111), petal = Path(svg: "M0-6C-17-16-18-38 0-47C18-38 17-16 0-6z")
                // Many blocks make narrow petals: one for each block all the same.
                let wide = min(1, max(0.42, 8 / Double(max(1, done.count))))
                for (index, area) in done.enumerated() {
                    var turned = middle
                    turned.rotate(by: .degrees(360 * Double(index) / Double(done.count)))
                    let shape = petal.applying(CGAffineTransform(scaleX: wide, y: 1))
                    turned.fill(shape, with: .color(p.solid(WidgetInk.board(area))))
                    turned.stroke(shape, with: .color(p.isTinted ? .black.opacity(0.4) : p.plain), lineWidth: 1.6)
                    turned.line("M0-14C-1-24 0-32 0-39", p.onSolid.opacity(0.35), 1.2)
                }
                middle.dot(0, 0, 11, p.isTinted ? .white : WidgetInk.black)
                if !p.isTinted, scheme == .dark { context.stroke(context.circle(114, 111, 11), with: .color(p.line), lineWidth: 1) }
                for index in 0..<7 { middle.dot(6 * cos(Double(index) * 0.9), 6 * sin(Double(index) * 0.9), 1.5, p.isTinted ? .black : .white) }
                middle.dot(0, 0, 1.8, p.isTinted ? .black : .white)
            } words: { board in
                board.text(done.isEmpty ? "A Bud" : "\(done.count)", 16, 45, done.isEmpty ? 27 : 34, p.ink, weight: .bold, width: 138)
                board.text(done.isEmpty ? "Tick one to open it." : "Done Today", 16, 65, 14, p.soft, width: 138)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func mug(_ caption: String, _ size: CGSize) -> some View {
        board(size) { $0.moved(48, 88).mug(p.ink, inside: p.solid(WidgetInk.indigo)) } words: { board in
            board.text(caption, 16, 29, 14, p.ink, width: 138)
            board.text("All Yours", 16, 64, 32, p.ink, weight: .bold, width: 140)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - When do I have to leave?

    @ViewBuilder
    private func leave(_ snapshot: WidgetSnapshot, travel: Int, _ size: CGSize) -> some View {
        if let next = snapshot.leaving(at: date, travel: travel) {
            let wait = HomeWidgetView.minutes(from: date, to: next.by), hot = wait <= 10
            let ink = p.onSolid, big = p.onSolid, hole = p.hole(hot ? WidgetInk.green : WidgetInk.board(next.item.area))
            board(size) { context in
                context.moved(20, 108).house(ink, hole: hole)
                context.moved(306, 108).pin(ink, hole: hole)
                let gone = min(1, max(0, Double(-wait) / Double(max(1, travel)))), count = min(20, max(5, travel / 2))
                for index in 0..<count {
                    let share = Double(index) / Double(count - 1), walked = wait < 0 && share <= gone
                    context.dot(74 + 222 * share, 138, walked ? 4.2 : 2.8, ink.opacity(walked ? 1 : 0.55))
                }
                if wait < 0 { context.dot(74 + 222 * gone, 138, 8, big) }
            } words: { board in
                board.text(wait < 0 ? "On the Way" : "Leave By", 20, 32, 14, ink, width: 110)
                board.text(wait < 0 ? "\(next.item.title) Starts" : "\(next.item.title) at \(CardTime.clock(next.item.start))", 344, 32, 14, ink, anchor: .trailing, width: 210)
                board.text(CardTime.clock(wait < 0 ? next.item.start : next.by), 20, 84, 54, big, weight: .bold, width: 170)
                board.text(wait > 0 ? "In \(CardTime.short(wait))" : wait == 0 ? "Go Now" : "\(short(next.item.start)) to Go", 344, 82, 24, big, weight: .bold, anchor: .trailing, width: 150)
                board.text("\(CardTime.short(travel)) Away", 185, 124, 13, ink, anchor: .center, width: 200)
            }
            .accessibilityElement(children: .combine)
        } else {
            board(size) { $0.moved(300, 24).house(p.solid(WidgetInk.teal), hole: p.isTinted ? .black.opacity(0.4) : p.plain) } words: { board in
                board.text("Leave By", 20, 34, 14, p.soft, width: 200)
                board.text("Nowhere to Be", 20, 86, 32, p.ink, weight: .bold, width: 320)
                board.text("Nothing else has a fixed time today.", 20, 114, 16, p.soft, width: 320)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Am I on track for the deadline?

    private func path(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let goal = snapshot.goal.flatMap { $0.days(from: date) >= 0 ? $0 : nil }, days = goal?.days(from: date) ?? 0
        return board(size) { context in
            context.dot(282, 56, 42, p.solid(WidgetInk.lavender, veil: 0.5).opacity(0.3))
            context.dot(282, 56, 28, p.solid(WidgetInk.lavender))
            let slopes: [String] = [scheme == .dark ? WidgetInk.indigo : "#A9A7FF", WidgetInk.sky, WidgetInk.teal, "#0A4A50"]
            let hills: [Color] = slopes.map { p.isTinted ? .white.opacity(0.08) : SharedColor.color(hex: $0) }
            for (hill, colour) in zip(["M0 104C50 92 96 98 140 86S214 62 250 70 322 84 364 64V170H0z", "M0 116C60 110 110 116 170 102S268 80 364 98V170H0z",
                                       "M0 128C70 116 140 134 210 122S310 102 364 116V170H0z", "M0 140C80 130 170 146 240 138S320 132 364 138V170H0z"], hills) {
                context.fill(hill, colour)
            }
            guard let goal else { return }
            // More than 24 cards: each dot stands for a few.
            let count = min(24, goal.total), done = goal.total == 0 ? 0 : goal.done * count / goal.total
            for (index, spot) in PathWay.spots(count).enumerated() {
                let radius = 4.6 - 2.3 * Double(index) / Double(count)
                if index == done {
                    context.dot(spot.x, spot.y, radius + 4, p.white.opacity(0.35))
                    context.dot(spot.x, spot.y, radius + 1, p.isTinted ? .black : WidgetInk.black)
                    context.stroke(context.circle(spot.x, spot.y, radius + 1), with: .color(p.white), lineWidth: 2)
                } else {
                    context.dot(spot.x, spot.y, radius, p.white.opacity(index < done ? 1 : 0.5))
                }
            }
        } words: { board in
            board.text(goal?.title ?? "No Deadline Ahead", 20, 30, 14, p.ink, width: 215)
            if let goal {
                let digits = Double(String(goal.left).count)
                board.text("\(goal.left)", 20, 74, 42, p.ink, weight: .bold, width: 90)
                board.text(goal.left == 1 ? "Card Left" : "Cards Left", 28 + 25 * digits, 58, 14, p.ink, width: 120)
                board.text(days == 0 ? "Due Today" : days == 1 ? "Due Tomorrow" : "\(days) Days to Go", 28 + 25 * digits, 75, 14, p.ink, width: 120)
                board.text(goal.pace(from: date), 20, 157, 13.5, .white, width: 324)
            } else {
                board.text("The next one with cards shows here.", 20, 157, 13.5, .white, width: 324)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - When am I free?

    @ViewBuilder
    private func free(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let left = snapshot.beforeFree(at: date)
        if let end = left.map({ max($0.end, date) }).max() {
            let rows = FreeRow.rows(left, at: date)
            board(size) { context in
                for row in rows { context.box(16, row.y, 138, row.height, 6, p.solid(WidgetInk.board(row.item.area), veil: 0.25)) }
            } words: { board in
                board.text("Free At", 16, 29, 14, p.ink, width: 138)
                board.text(CardTime.clock(end), 16, 70, 40, p.ink, weight: .bold, width: 138)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    let ink = p.onSolid, base = row.y + row.height / 2
                    board.text(row.item.title, 24, base + 4.6, 13, ink, width: 78)
                    board.text(row.minutes < 100 ? "\(row.minutes) Min" : "\(row.minutes / 60) Hr", 147, base + 4.4, 12, ink, anchor: .trailing, width: 40)
                }
                if left.count > rows.count { board.text("\(left.count - rows.count) More", 16, 156, 13, p.soft, width: 138) }
            }
            .accessibilityElement(children: .combine)
        } else {
            mug("Free Now", size)
        }
    }

    // MARK: - Is this a good week?

    private func week(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let days = snapshot.focusWeek(at: date), today = WidgetDay.weekday(date), done = days[today], usual = snapshot.usualFocus(at: date)
        let scale = 54 / Double(max(60, usual ?? 0, days.max() ?? 0))
        let words: String = if let usual {
            done >= usual ? (done == usual ? "A Usual Day Today" : "\(CardTime.short(done - usual)) Over Usual")
                : WidgetDay.isEvening(date) ? "Enough for today." : "\(CardTime.short(usual - done)) to Your Usual"
        } else {
            done > 0 ? "A good start." : "It fills as you finish."
        }
        return board(size) { context in
            for (index, minutes) in days.enumerated() {
                let height = max(3, Double(minutes) * scale)
                context.box(16 + Double(index) * 20.5, 142 - height, 15, height, min(4, height / 2), minutes == 0 ? p.line : p.solid(index == today ? WidgetInk.indigo : WidgetInk.sky, veil: index == today ? 0.7 : 0.4))
            }
            if let usual {
                let y = 142 - Double(usual) * scale
                context.line("M16 \(y)H152", p.ink.opacity(0.65), 1.5, dash: [1, 4])
            }
        } words: { board in
            board.text("Focus This Week", 16, 29, 14, p.ink, width: 138)
            board.text(CardTime.short(days.reduce(0, +)), 16, 62, 31, p.ink, weight: .bold, width: 138)
            board.text(words, 16, 80, 12.5, p.soft, width: 140)
            ForEach(0..<7, id: \.self) { index in
                board.text(String(Array("MTWTFSS")[index]), 23.5 + Double(index) * 20.5, 157, 11, index == today ? p.ink : p.soft, weight: index == today ? .heavy : .semibold, anchor: .center, width: 20)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - How far am I in my book?

    private func reading(_ title: String, pages: Int, _ size: CGSize) -> some View {
        let page = min(book?.page ?? 0, pages)
        return board(size) { BookDrawing(ink: p, share: Double(page) / Double(pages)).draw(in: $0) } words: { board in
            board.text(title, 182, 32, 14, p.soft, width: book?.before == nil ? 162 : 126)
            board.text("\(page)", 182, 70, 36, p.ink, weight: .bold, width: 90)
            board.text("of \(pages)", 190 + 21.5 * Double(String(page).count), 70, 15, p.soft, width: 80) // in a sentence
            board.text(finish(pages: pages), 182, 95, 14.5, p.ink, width: 166)
            readButton(10, title, pages, x: 182, width: 92, isMain: true, board)
            readButton(25, title, pages, x: 282, width: 62, isMain: false, board)
            if book?.before != nil {
                Button(intent: ReadPagesIntent(book: title, pages: pages, step: 0)) {
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 13 * board.scale, weight: .bold)).foregroundStyle(p.ink)
                        .frame(width: 32 * board.scale, height: 32 * board.scale).background(Circle().fill(p.line))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Take the Last Tap Back")
                .offset(x: 314 * board.x, y: 12 * board.y)
            }
        }
    }

    private func readButton(_ step: Int, _ title: String, _ pages: Int, x: Double, width: Double, isMain: Bool, _ board: Board) -> some View {
        Button(intent: ReadPagesIntent(book: title, pages: pages, step: step)) {
            Text("+\(step)").font(.system(size: 16 * board.scale, weight: .bold)).monospacedDigit()
                .foregroundStyle(isMain && !p.isTinted ? p.plain : p.ink)
                .frame(width: width * board.scale, height: 40 * board.scale)
                .background(Capsule().fill(isMain ? (p.isTinted ? .white.opacity(0.3) : p.ink) : p.line))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Read \(step) Pages")
        .offset(x: x * board.x, y: 110 * board.y)
    }

    private func finish(pages: Int) -> String {
        guard let book, book.page > 0 else { return "Tap when you have read." }
        if book.page >= pages { return "You finished it." }
        guard let day = book.finishDay(pages: pages, at: date) else { return "\(pages - book.page) pages to go." }
        return "Finished by \(CardTime.text(day, "d MMMM"))"
    }

    private func short(_ later: Date) -> String { CardTime.short(HomeWidgetView.minutes(from: date, to: later)) }

    // MARK: - His two pages

    private func rest(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let ink = p.onSolid, next = snapshot.withoutWork().left(at: date).first { $0.start > date }
        return board(size) { $0.moved(262, 54).mug(ink, inside: p.isTinted ? p.line : p.white) } words: { board in
            board.text("After 19:00", 20, 32, 14, ink, width: 220)
            board.text("All Yours Now", 20, 76, 30, ink, weight: .bold, width: 235)
            board.text("No work until tomorrow.", 20, 103, 16, ink, width: 235)
            if let next { board.text("\(next.title) at \(CardTime.clock(next.start))", 20, 146, 14, ink, width: 235) }
        }
        .accessibilityElement(children: .combine)
    }

    private func back(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let ink = p.onSolid, back = snapshot.more?.back
        return board(size) { _ in } words: { board in
            board.text("Welcome Back", 20, 32, 14, ink, width: 320)
            board.text("One Small Start", 20, 66, 29, ink, weight: .bold, width: 324)
            board.text(back?.step ?? "", 20, 92, 16, ink, width: 324, lines: 2)
            board.text("Two minutes counts.", 20, 146, 14, ink, width: 200)
            if let id = back?.blockId {
                Button(intent: CardButtonIntent(.start, blockId: id)) { pill("play.fill", "Start", board) }
                    .buttonStyle(.plain).offset(x: 246 * board.x, y: 116 * board.y)
            } else {
                // No block to start yet: a tap anywhere opens the app, which has the same way back in.
                pill("arrow.up.right", "Open", board).offset(x: 246 * board.x, y: 116 * board.y)
            }
        }
    }

    private func pill(_ symbol: String, _ words: String, _ board: Board) -> some View {
        HStack(spacing: 7 * board.scale) {
            Image(systemName: symbol).font(.system(size: 13 * board.scale, weight: .bold))
            Text(words).font(.system(size: 15 * board.scale, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(p.onButton)
        .padding(.horizontal, 8 * board.scale)
        .frame(width: 98 * board.scale, height: 38 * board.scale)
        .background(Capsule().fill(p.button))
    }

    private func tomorrow(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let first = snapshot.firstTomorrow(at: date), day = snapshot.dayAhead(1, from: date)
        let special = snapshot.more?.dates.first { $0.day == day }?.title
        return board(size) { context in
            context.fill(context.circle(126, 42, 19).subtracting(context.circle(135, 34, 17)), with: .color(p.solid(WidgetInk.lavender)))
            for (x, y, radius) in [(98.0, 62.0, 2.0), (90, 38, 1.6), (150, 70, 1.6)] { context.dot(x, y, radius, p.solid(WidgetInk.sky)) }
        } words: { board in
            board.text("Tomorrow", 16, 29, 14, p.ink, width: 84)
            board.text(first == nil ? "Nothing Planned" : "Nothing Until", 16, 92, 14, p.soft, width: 138)
            board.text(first.map { CardTime.clock($0.start) } ?? "Open", 16, 126, 36, p.ink, weight: .bold, width: 138)
            board.text(special ?? first?.title ?? "Plan it when you like.", 16, 152, 13.5, p.ink, width: 140)
        }
        .accessibilityElement(children: .combine)
    }

    private func meal(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let meal = snapshot.nextMeal(at: date), ink = p.onSolid, name = meal?.name ?? "Pick Anything", long = name.count > 16
        let isTomorrow = meal.map { WidgetDay.days(from: date, to: $0.at) > 0 } ?? false
        return board(size) { context in
            var small = context.moved(85, 74)
            small.scaleBy(x: 0.9, y: 0.9)
            small.bowl(ink, inside: p.isTinted ? p.line : p.white)
        } words: { board in
            board.text(meal.map { "\(isTomorrow ? "Tomorrow" : $0.slot) at \(CardTime.clock($0.at))" } ?? "Next Meal", 16, 29, 14, ink, width: 140)
            board.text(name, 16, long ? 130 : 134, long ? 15.5 : 17, ink, weight: .bold, width: 140, lines: long ? 2 : 1)
            if !long { board.text(meal?.note ?? "Nothing is planned.", 16, 154, 13.5, ink, width: 140) }
        }
        .accessibilityElement(children: .combine)
    }

    private func gym(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let gym = snapshot.more?.gym, ink = p.onSolid
        let days = gym?.day.map { WidgetDay.days(from: date, to: $0.addingTimeInterval(12 * 3600)) }
        let when: String = switch days {
        case .some(0): "Today at the Gym"
        case .some(1): "Tomorrow at the Gym"
        case .some(let count) where count > 1: "\(CardTime.text(gym?.day ?? date, "EEEE")) at the Gym"
        default: "Next at the Gym"
        }
        return board(size) { context in
            context.moved(254, 78).lifter(ink, body: p.isTinted ? p.white.opacity(0.5) : p.white, hole: p.hole(WidgetInk.teal))
        } words: { board in
            board.text(when, 20, 32, 14, ink, width: 150)
            board.text(gym?.name ?? "Pick a Day", 20, 72, 34, ink, weight: .bold, width: 158)
            board.text(gym?.first ?? "Your days are in the app.", 20, 99, 16, ink, width: 170)
            if let gym {
                board.text(gym.sets, 20, 119, 14, ink, width: 170)
                if gym.others > 0 { board.text("\(gym.others) More After That", 20, 150, 14, ink, width: 170) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func fresh(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let idea = WidgetSnapshot.daily(snapshot.more?.ideas ?? [], at: date), ink = p.onSolid
        return board(size) { context in
            context.fill("M170 34L132 52l8 24-22 20 10 26-14 22 12 26h44z", p.solid("#8F8CFF", veil: 0.12))
            context.fill("M170 60l-18 12 6 22-16 20 8 24-8 32h28z", p.solid(WidgetInk.lavender, veil: 0.12))
            let veil = Color.white.opacity(0.6)
            let holds: [Color] = p.isTinted ? [veil, veil, veil] : [WidgetInk.black, .white, SharedColor.color(hex: WidgetInk.green)]
            for (x, y, colour) in [(134.0, 62.0, 0), (126, 97, 1), (134, 126, 2), (156, 86, 0), (154, 132, 1)] {
                context.moved(x, y).fill("M-6 3l3-8 8-1 3 7-5 5z", holds[colour])
            }
        } words: { board in
            board.text("Something New", 16, 29, 14, ink, width: 138)
            board.text(idea ?? "Your Next Idea", 16, 102, 21, ink, weight: .bold, width: 102, lines: 2)
            board.text(idea == nil ? "Add one to Adventures." : "From Your List", 16, 152, 13.5, ink, width: 104)
        }
        .accessibilityElement(children: .combine)
    }

    private func learn(_ snapshot: WidgetSnapshot, _ size: CGSize) -> some View {
        let lesson = WidgetSnapshot.daily(snapshot.more?.lessons ?? [], at: date)
        return board(size) { context in
            context.fill("M92 24h50c8 0 13 5 13 13v20c0 8-5 13-13 13h-24l-13 12V70h-13c-8 0-13-5-13-13V37c0-8 5-13 13-13z", p.solid(WidgetInk.sky))
            context.line("M95 41h44M95 54h28", p.onSolid, 4.5)
        } words: { board in
            board.text("Learn", 16, 29, 14, p.ink, width: 60)
            board.text(lesson?.name ?? "Anything", 16, 112, 24, p.ink, weight: .bold, width: 140)
            board.text(lesson?.step ?? "Open one page of it.", 16, 134, 13.5, p.soft, width: 140, lines: 2)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - The board

    private func board<Words: View>(_ size: CGSize, picture: @escaping (GraphicsContext) -> Void, @ViewBuilder words: (Board) -> Words) -> some View {
        let board = Board(x: size.width / width, y: size.height / 170)
        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.scaleBy(x: board.x, y: board.y)
                picture(context)
            }
            .accessibilityHidden(true)
            words(board)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// The ground of a widget: its own view, so that it follows light and dark by itself.
struct HomeWidgetBackground: View {
    let view: HomeWidgetView
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    private var knows: Bool { view.snapshot?.knowsDay(of: view.date) == true }

    private func isHot(_ travel: Int) -> Bool {
        view.snapshot?.leaving(at: view.date, travel: travel).map { HomeWidgetView.minutes(from: view.date, to: $0.by) <= 10 } == true
    }

    var body: some View {
        let p = WidgetInk.set(scheme, tinted: mode != .fullColor)
        if let colour { p.ground(colour) } else { p.plain }
    }

    /// A board's colour for what he does now or goes to; plain for what only tells him something.
    private var colour: String? {
        guard let snapshot = view.snapshot else { return nil }
        switch view.kind {
        case .next where knows:
            let shown = snapshot.shown(at: view.date)
            let block = shown.now ?? shown.next.flatMap { DayWidgetView.isToday($0, at: view.date) ? $0 : nil }
            return block.map { WidgetInk.board($0.area) } ?? WidgetInk.lavender
        case .leave(let travel) where knows:
            guard let next = snapshot.leaving(at: view.date, travel: travel) else { return nil }
            return isHot(travel) ? WidgetInk.green : WidgetInk.board(next.item.area)
        case .meal: return WidgetInk.aqua
        case .rest: return WidgetInk.lavender
        case .back: return WidgetInk.sky
        case .gym: return WidgetInk.teal
        case .fresh: return WidgetInk.indigo
        default: return nil
        }
    }
}

/// Puts words where the drawing has them: `y` is the line they stand on.
struct Board {
    let x: Double
    let y: Double
    var scale: Double { min(x, y) }

    func text(_ words: String, _ left: Double, _ base: Double, _ size: Double, _ color: Color, weight: Font.Weight = .semibold,
              anchor: HorizontalAlignment = .leading, width: Double, lines: Int = 1) -> some View {
        let side: Alignment = anchor == .leading ? .leading : anchor == .trailing ? .trailing : .center
        return Text(words)
            .font(.system(size: size * scale, weight: weight)).tracking(size > 26 ? -size * 0.03 * scale : 0).monospacedDigit()
            .lineLimit(lines).minimumScaleFactor(0.62).foregroundStyle(color)
            .contentTransition(.numericText())
            .frame(width: width * x, alignment: side)
            .fixedSize(horizontal: false, vertical: true)
            .alignmentGuide(.leading) { $0[anchor] - left * x }
            .alignmentGuide(.top) { $0[.firstTextBaseline] - base * y }
    }
}

/// The filled part of Next Up's bar, as shares of its length. On now: the time gone. Next: from now to the
/// next thing after it, with the block's own length standing where it will be.
struct NextBar: Equatable {
    var from: Double
    var width: Double

    init(block: WidgetSnapshot.Item, after: WidgetSnapshot.Item?, isOn: Bool, date: Date) {
        let need = max(60, block.end.timeIntervalSince(block.start))
        if isOn {
            from = 0
            width = min(1, max(0, date.timeIntervalSince(block.start) / need))
        } else {
            let wait = max(0, block.start.timeIntervalSince(date))
            let room = max(need, min(after.map { $0.start.timeIntervalSince(block.start) } ?? need + 1800, 7200))
            from = wait / (wait + room)
            width = need / (wait + room)
        }
    }
}

/// Free At's blocks by name: the longer ones are taller, and three fit.
struct FreeRow {
    let item: WidgetSnapshot.Item
    let minutes: Int
    let y: Double
    let height: Double

    static func rows(_ items: [WidgetSnapshot.Item], at date: Date) -> [FreeRow] {
        let shown = items.prefix(items.count > 3 ? 2 : 3)
        let minutes = shown.map { max(0, HomeWidgetView.minutes(from: max($0.start, date), to: $0.end)) }
        let room = (items.count > 3 ? 54.0 : 72.0) - Double(shown.count - 1) * 3 - Double(shown.count) * 18
        var y = 84.0
        return zip(shown, minutes).map { item, length in
            let height = 18 + room * Double(length) / Double(max(1, minutes.reduce(0, +)))
            defer { y += height + 3 }
            return FreeRow(item: item, minutes: length, y: y, height: height)
        }
    }
}

/// The way through the hills to the sun, in even steps that get smaller with distance.
enum PathWay {
    private static let bends: [(Double, Double)] = [(344, 150), (296, 134), (222, 128), (216, 112), (262, 106), (322, 102), (318, 88), (272, 82), (280, 60)]

    static func spots(_ count: Int) -> [CGPoint] {
        guard count > 0 else { return [] }
        let points = (0...400).map { at(Double($0) / 400) }
        var lengths = [0.0]
        for index in 1...400 {
            let step = hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y)
            lengths.append(lengths[index - 1] + step / (5.6 - 3.4 * Double(index) / 400))
        }
        return (0..<count).map { index in
            let goal = lengths[400] * Double(index) / (Double(count) - 0.4)
            return points[lengths.firstIndex { $0 >= goal } ?? 400]
        }
    }

    private static func at(_ share: Double) -> CGPoint {
        let x = share * Double(bends.count - 1), index = min(bends.count - 2, Int(x)), f = x - Double(index)
        func bend(_ i: Int) -> (Double, Double) { bends[max(0, min(bends.count - 1, i))] }
        func curve(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
            let line = 2 * b + (c - a) * f, square = (2 * a - 5 * b + 4 * c - d) * f * f, cube = (3 * b - a - 3 * c + d) * f * f * f
            return 0.5 * (line + square + cube)
        }
        let (a, b, c, d) = (bend(index - 1), bend(index), bend(index + 1), bend(index + 2))
        return CGPoint(x: curve(a.0, b.0, c.0, d.0), y: curve(a.1, b.1, c.1, d.1))
    }
}

/// An open book: the left pile grows and the right one shrinks, as in the hands.
private struct BookDrawing {
    let ink: WidgetInk
    let share: Double
    private let spine = 84.0, base = 138.0

    func draw(in context: GraphicsContext) {
        context.fill(Path(ellipseIn: CGRect(x: 6, y: 140, width: 156, height: 12)), with: .color(.black.opacity(0.12)))
        context.box(8, base - 2, 152, 8, 3, ink.solid(WidgetInk.teal))
        for (x, height, isLeft) in [(14.0, 7 + 38 * share, true), (154.0, 7 + 38 * (1 - share), false)] {
            let front = Path(svg: "M\(spine) \(base)L\(x) \(base)L\(x) \(base - height)C\(along(x, 0.55)) \(base - height - 12) \(along(x, 0.15)) \(base - height * 0.9 - 6) \(spine) \(base - 12)z")
            context.fill(front, with: .color(ink.page))
            var inside = context
            inside.clip(to: front)
            for index in 0..<Int((height / 3.2).rounded()) {
                let k = Double(index)
                inside.line("M\(x) \(base - 2 - k * 3.2)C\(along(x, 0.5)) \(base - 4 - k * 3.5) \(along(x, 0.15)) \(base - 3 - k * 3) \(spine) \(base - 1 - k * 0.7)", ink.edge, 0.8)
            }
            let turn = isLeft ? 12.0 : -12.0
            let sheet = "M\(x) \(base - height)C\(along(x, 0.55)) \(base - height - 12) \(along(x, 0.15)) \(base - height * 0.9 - 6) \(spine) \(base - 12)"
                + "L\(spine) \(base - 62)C\(along(x, 0.15)) \(base - height * 0.9 - 52) \(along(x, 0.5)) \(base - height - 56) \(x + turn) \(base - height - 44)z"
            context.fill(sheet, ink.page)
            context.line(sheet, ink.edge, 0.8)
            for index in 0..<5 {
                let k = Double(index), y = base - height - 8 - k * 7.4, q = isLeft ? k * 2 : -k * 2
                context.line("M\(x + (isLeft ? 13 : -13) + q) \(y - 2)Q\(along(x, 0.5) + q * 0.5) \(y - 9) \(along(x, 0.24)) \(y - 3 + height * 0.12)",
                             SharedColor.color(hex: "#4A4A40").opacity(0.32), 1.6)
            }
        }
        context.line("M\(spine) \(base - 12)V\(base - 62)", .black.opacity(0.18), 2)
        context.fill("M87 78C93 98 88 118 92 150l5-5 4 6C97 118 100 98 94 77z", ink.solid(WidgetInk.indigo, veil: 0.7))
    }

    private func along(_ x: Double, _ part: Double) -> Double { spine + (x - spine) * part }
}
