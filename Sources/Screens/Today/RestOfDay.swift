import SwiftUI

/// "Free the rest of today" (Akash, 25 Dec 2026): what comes off when he calls it a day, and what
/// stays. Pure, so it is tested without views.
struct RestOfDay: Equatable, Identifiable {
    struct Item: Equatable, Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let area: BlockArea
        /// A shift or a lecture stays whatever he taps.
        let isFixed: Bool
        /// Without a tap from him.
        let comesOff: Bool
        /// Where it goes when it comes off.
        let goes: String
    }

    let day: String
    let items: [Item]
    var id: String { day }

    /// Work comes off, and so does what he missed. His interests and hobbies stay (Akash, 25 Dec 2026):
    /// the server gives the blocks of the Interests and Adventures boards the kind "free", the gym is on
    /// his Interests board, and `hobbies` are the titles of his to-dos from there. Daily routines and meals
    /// stay too: a rest is not a night without brushing his teeth. Nil with nothing to take off ahead.
    static func make(_ blocks: [Block], day: String, now: Date, summary: NowSummary, routines: RoutinesPayload,
                     hobbies: Set<String> = []) -> RestOfDay? {
        let ahead = Set(TodayView.blocksAhead(blocks, now: now, summary: summary).map(\.id))
        let missed = Set(summary.missed)
        let items = blocks.compactMap { block -> Item? in
            guard let start = block.start, let end = block.end, ahead.contains(block.id) || missed.contains(block.id) else { return nil }
            let routine = block.linkType == "routine" ? routines.routine(named: block.link, title: block.title) : nil
            let isFixed = block.kind == "fixed"
            let isHobby = block.kind == "free" || block.linkType == "split" || hobbies.contains(block.link ?? "")
            let stays = isFixed || isHobby || block.linkType == "recipe" || routine?.isDaily == true
            // One that is over already and would stay has nothing to ask.
            if stays, !ahead.contains(block.id) { return nil }
            let goes = block.chunkId != nil ? "Goes Back to Its Board" : routine?.status == "task" ? "Stays in Your To-Dos" : "Off Today"
            return Item(id: block.id, title: block.title, start: start, end: end, area: block.area,
                        isFixed: isFixed, comesOff: !stays, goes: goes)
        }
        guard items.contains(where: { $0.comesOff && ahead.contains($0.id) }) else { return nil }
        return RestOfDay(day: day, items: items)
    }

    /// What comes off once he has switched the ones in `switched`.
    func off(_ switched: Set<String>) -> [Item] { items.filter { !$0.isFixed && $0.comesOff != switched.contains($0.id) } }
    func staying(_ switched: Set<String>) -> [Item] { items.filter { $0.isFixed || $0.comesOff == switched.contains($0.id) } }

    /// To-dos he does for himself.
    static func hobbies(_ tasks: [PlannerTask]) -> Set<String> {
        Set(tasks.filter { ["interests", "free time", "adventures"].contains(($0.area ?? "").lowercased()) }.map(\.title)) // not a label
    }

    /// The next card of each Interests and Adventures list, for the free time. The server gives only those
    /// the kind "life" (src/planner/boards-read.js). Not one that is on a day already, or done today.
    static func ideas(_ chunks: [NightChunk], blocks: [Block], day: String) -> [NightChunk] {
        let placed = Set(blocks.filter { $0.state != Block.stateNotNeeded && $0.day >= day }.compactMap(\.chunkId))
        return chunks.filter { $0.kind == "life" && !placed.contains($0.id) }
    }
}

/// The day he freed and what came off it, kept on this phone: Today stays calm for the rest of that
/// day, also after a relaunch, and can bring the blocks back.
struct FreedDay: Equatable {
    static let key = "today.freedDay"

    let day: String
    let ids: [String]

    /// "2026-12-25\n<id>\n<id>"
    var text: String { ([day] + ids).joined(separator: "\n") }

    init(day: String, ids: [String]) {
        self.day = day
        self.ids = ids
    }

    init?(text: String) {
        let parts = text.split(separator: "\n").map(String.init)
        guard let day = parts.first else { return nil }
        self.init(day: day, ids: Array(parts.dropFirst()))
    }

    /// The ones that can still come back: off the day, not over yet, and with nothing in their place since.
    func canReturn(_ blocks: [Block], now: Date) -> [Block] {
        // Not a shift it lay under before: the server takes it back there, and refuses it over a new one.
        var busy = QuickWhen.busy(blocks.filter { $0.kind != "fixed" }, day: day)
        var back: [Block] = []
        for block in blocks where block.day == day && ids.contains(block.id) && block.state == Block.stateNotNeeded {
            guard let start = block.start, let end = block.end, end > now,
                  DayMoves.isFree(start, length: end.timeIntervalSince(start), busy: busy) else { continue }
            busy.append((start, end))
            back.append(block)
        }
        return back
    }
}

/// The button under the Now card.
struct FreeRestRow: View {
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: action) {
            HStack(spacing: Tokens.Space.s3) {
                AreaTile(symbol: "cup.and.saucer", area: .free)
                Text("Free the Rest of Today")
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .scaledFont(14, weight: .semibold)
                    .foregroundStyle(palette.muted)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(palette.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, Tokens.Space.s2)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .card(RowCorners.outer, fill: palette.paper3)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Shows what comes off first")
        .accessibilityIdentifier("today.freeRest")
    }
}

/// What comes off and what stays, each with a button to switch it, and one slide to do it.
struct FreeRestSheet: View {
    let rest: RestOfDay
    let onConfirm: ([String]) -> Void
    @State private var switched: Set<String> = []
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let off = rest.off(switched)
        let staying = rest.staying(switched)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                    VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                        Text("Free the Rest of Today")
                            .scaledDisplay(Tokens.Text.xl, digits: false)
                            .foregroundStyle(palette.ink)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("screen.freeRest")
                        Text("Nothing is deleted. You can bring it back.")
                            .scaledFont(Tokens.Text.md)
                            .foregroundStyle(palette.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    group("Comes Off", off, isOff: true, palette: palette)
                    group("Stays", staying, isOff: false, palette: palette)
                }
                .padding(Tokens.Space.s4)
                .padding(.top, Tokens.Space.s4)
            }
            .scrollBounceBehavior(.basedOnSize)
            SlideToConfirm(title: "Slide to Free Your Day", id: "freeRest.confirm") { onConfirm(off.map(\.id)) }
                .disabled(off.isEmpty)
                .allowsHitTesting(!off.isEmpty)
                .opacity(off.isEmpty ? Tokens.Alpha.disabled : 1)
                .padding(Tokens.Space.s4)
        }
        .background(palette.paper.ignoresSafeArea())
    }

    @ViewBuilder
    private func group(_ title: String, _ items: [RestOfDay.Item], isOff: Bool, palette: Tokens.Palette) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                Text(title)
                    .scaledFont(Tokens.Text.sm, weight: .medium, relativeTo: .subheadline)
                    .foregroundStyle(palette.muted)
                    .padding(.leading, Tokens.Space.s1)
                    .accessibilityAddTraits(.isHeader)
                ForEach(items) { row($0, isOff: isOff, palette: palette) }
            }
        }
    }

    private func row(_ item: RestOfDay.Item, isOff: Bool, palette: Tokens.Palette) -> some View {
        let length = TimelineLayout.durationText(minutes: Int(item.end.timeIntervalSince(item.start) / 60))
        return HStack(spacing: Tokens.Space.s3) {
            Capsule()
                .fill(item.area.fill(palette))
                .frame(width: 8, height: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                Text("\(TimelineLayout.clock(item.start)), \(length)" + (isOff ? ". \(item.goes)" : ""))
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(palette.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if !item.isFixed {
                Button(isOff ? "Keep" : "Take Off") {
                    Haptics.play(.drop)
                    withAnimation(Motion.state(reduceMotion)) { switched.formSymmetricDifference([item.id]) }
                }
                .buttonStyle(PillButtonStyle(primary: false))
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel((isOff ? "Keep " : "Take Off ") + item.title)
                .accessibilityIdentifier("freeRest.switch.\(item.id)")
            }
        }
        .padding(Tokens.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: palette.paper3)
    }
}

/// Stands where the Now card does once he has freed the day: no countdown, no Start, nothing missed.
struct RestCard: View {
    /// What is still to come, if anything stayed.
    let next: (title: String, start: Date)?
    /// How many blocks can still come back; 0 hides the button.
    let returning: Int
    let onBringBack: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let shape = RoundedRectangle(cornerRadius: NowCard.radius, style: .continuous)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            if let next {
                Text("Free Until \(TimelineLayout.clock(next.start))")
                    .scaledFont(15, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(palette.muted)
            }
            Text("The Rest of Today Is Yours")
                .scaledDisplay(Tokens.Text.xxl, digits: false)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("rest.title")
                .padding(.top, Tokens.Space.s6)
            Text(next.map { "Next is \($0.title) at \(TimelineLayout.clock($0.start))." } ?? "Nothing else is planned.")
                .scaledFont(Tokens.Text.md, digits: true)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("rest.next")
            if returning > 0 {
                Button(returning == 1 ? "Bring It Back" : "Bring Them Back", action: onBringBack)
                    .buttonStyle(GlowButtonStyle(primary: false))
                    .accessibilityHint(returning == 1 ? "Puts the block back on today" : "Puts \(returning) blocks back on today")
                    .accessibilityIdentifier("rest.back")
                    .padding(.top, Tokens.Space.s3)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(palette.ink)
        .padding(Tokens.Space.s4 + 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            AreaLight(area: .free, level: 0.34)
                .clipShape(shape)
                .overlay { shape.stroke(palette.ink.opacity(0.06), lineWidth: 1) }
                .shadow(color: Color.black.opacity(scheme == .dark ? 0 : 0.08), radius: 18, x: 0, y: 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.rest")
    }
}

/// The free time from now to what comes next.
struct FreeTime: Equatable {
    /// Less room than this is not worth a start.
    static let leastMinutes = 15

    let start: Date
    let end: Date

    var minutes: Int { Int(end.timeIntervalSince(start) / 60) }

    /// Nil with a block on now, or with little room before the next one. `until` is when the day ends.
    static func now(_ blocks: [Block], now: Date, until: Date) -> FreeTime? {
        let held = blocks.filter { $0.state != Block.stateNotNeeded }.compactMap { block -> (start: Date, end: Date, isDone: Bool)? in
            guard let start = block.start, let end = block.end else { return nil }
            // The server holds a ticked block's time only up to the tick (heldEnd in src/planner/day-actions.js).
            let ticked = block.state == Block.stateDone ? block.changedAt.flatMap(ISOTime.parse) : nil
            return (start, ticked.map { max(start, min(end, $0)) } ?? end, block.isFinished)
        }
        if held.contains(where: { !$0.isDone && $0.start <= now && now < $0.end }) { return nil }
        // On a 5 minute mark, but never over what came before: the server refuses a new block there.
        let before = held.filter { $0.start <= now }.map(\.end).max()
        let start = max(DayMoves.roundedDown(now), before ?? .distantPast)
        let end = min(held.map(\.start).filter { $0 > now }.min() ?? until, until)
        guard end.timeIntervalSince(max(start, now)) >= TimeInterval(leastMinutes * 60) else { return nil }
        return FreeTime(start: start, end: end)
    }

    /// How long a card gets: its own length (half an hour without one), or what there is.
    func minutes(for idea: NightChunk) -> Int { min(idea.min > 0 ? idea.min : 30, minutes) }
}

/// "When You Feel Like It": up to three things he enjoys, each one tap from starting. Nothing is
/// planned, nothing buzzes, and leaving them all alone misses nothing.
struct FeelLikeItList: View {
    /// Paused on 28 Dec 2026, until how the app offers things is settled. Today shows no list while this is false.
    static let isShown = false
    static let most = 3

    let ideas: [NightChunk]
    let free: FreeTime
    let onStart: (NightChunk) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("When You Feel Like It")
                .scaledFont(Tokens.Text.md, weight: .medium)
                .foregroundStyle(palette.muted)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("feel.title")
                .padding(.leading, Tokens.Space.s1)
            ForEach(ideas.prefix(FeelLikeItList.most)) { row($0, palette: palette) }
        }
        .accessibilityElement(children: .contain)
    }

    private func row(_ idea: NightChunk, palette: Tokens.Palette) -> some View {
        let about = "\(idea.board) · \(TimelineLayout.durationText(minutes: free.minutes(for: idea)))"
        return Button { onStart(idea) } label: {
            HStack(spacing: Tokens.Space.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(idea.title)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                    Text(about)
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(palette.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.system(size: 15, weight: .medium))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(palette.ink)
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s3)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.tabbar, alignment: .leading)
            .card(fill: palette.paper3)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Start \(idea.title), \(about)")
        .accessibilityIdentifier("feel.start.\(idea.id)")
    }
}
