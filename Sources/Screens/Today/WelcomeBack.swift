import SwiftData
import SwiftUI

/// When Today leads with the welcome back, and the free time it offers. Pure, so it is tested
/// without views.
struct WelcomeBack: Equatable {
    /// Less room than this is not worth a start.
    static let leastMinutes = 15
    /// A way back in is a short start, not the whole card.
    static let mostMinutes = 30

    let items: [RestartPayload.Item]
    let start: Date
    /// When the free time ends: the next block, or the end of his day.
    let end: Date

    var minutes: Int { min(WelcomeBack.mostMinutes, Int(end.timeIntervalSince(start) / 60)) }

    /// `day` is the day on show, `blocks` what is on it, `until` when it ends. Nil once he has
    /// started or ticked something today (the server says so too, at the next sync), with a block on
    /// now, with no room before the next one, and in the evening when nothing more is planned.
    static func make(_ payload: RestartPayload?, blocks: [Block], day: String, now: Date, until: Date) -> WelcomeBack? {
        guard let payload, !payload.items.isEmpty, payload.day == day, day == DayKey.key(for: now) else { return nil }
        if blocks.contains(where: { $0.state == Block.stateDone || $0.state == Block.stateStarted }) { return nil }
        let open = blocks.filter { $0.state != Block.stateNotNeeded }
        if open.contains(where: { ($0.start ?? .distantFuture) <= now && now < ($0.end ?? .distantPast) }) { return nil }
        let next = open.compactMap(\.start).filter { $0 > now }.min()
        let hour = DayKey.calendar.component(.hour, from: now)
        // The day runs to 04:00.
        if next == nil, hour >= QuickWhen.eveningHour || hour < 4 { return nil }
        // On a 5 minute mark, but never over the block that has just ended.
        let before = open.compactMap(\.end).filter { $0 <= now }.max()
        let start = max(DayMoves.roundedDown(now), before ?? .distantPast)
        let end = min(next ?? until, until)
        guard end.timeIntervalSince(now) >= TimeInterval(leastMinutes * 60) else { return nil }
        return WelcomeBack(items: Array(payload.items.prefix(3)), start: start, end: end)
    }
}

/// The first look after some days away: up to three ways in, each its first step, and nothing about
/// what went by. It stands where the Now card does.
struct WelcomeBackCard: View {
    let back: WelcomeBack
    let today: String
    let onStart: (RestartPayload.Item) -> Void
    let onElse: () -> Void
    let onNotNow: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let shape = RoundedRectangle(cornerRadius: NowCard.radius, style: .continuous)
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            Text("Free Until \(TimelineLayout.clock(back.end))")
                .scaledFont(15, relativeTo: .subheadline, digits: true)
                .foregroundStyle(palette.muted)
            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                Text("Welcome Back")
                    .scaledDisplay(Tokens.Text.xl, relativeTo: .title2, digits: false)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("back.title")
                Text("Pick one and take its first step.")
                    .scaledFont(16, relativeTo: .callout)
                    .foregroundStyle(palette.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: Tokens.Space.s2) {
                ForEach(back.items) { row($0, palette: palette) }
            }
            buttons
        }
        .foregroundStyle(palette.ink)
        .padding(Tokens.Space.s4 + 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            AreaLight(area: .education, level: 0.2, moving: false)
                .clipShape(shape)
                .overlay { shape.stroke(palette.ink.opacity(0.06), lineWidth: 1) }
                .shadow(color: Color.black.opacity(scheme == .dark ? 0 : 0.08), radius: 18, x: 0, y: 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.back")
    }

    private func row(_ item: RestartPayload.Item, palette: Tokens.Palette) -> some View {
        let about = about(item)
        return Button { onStart(item) } label: {
            HStack(spacing: Tokens.Space.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.opens)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                    if !about.isEmpty {
                        Text(about)
                            .scaledFont(Tokens.Text.sm, relativeTo: .subheadline)
                            .foregroundStyle(palette.muted)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.system(size: 15, weight: .medium))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s3)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.tabbar, alignment: .leading)
            .card(fill: palette.paper3)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Start: \(item.opens)" + (about.isEmpty ? "" : ". \(about)"))
        .accessibilityIdentifier("back.start.\(item.chunkId)")
    }

    /// "Module A: practice set 3 · Due in 9 days": the card, unless it is the line above, and its date.
    private func about(_ item: RestartPayload.Item) -> String {
        [item.opens == item.title ? nil : item.title, item.dueDay.map { TimelineLayout.dueLabel($0, today: today) }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private var buttons: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2))
            : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        return layout {
            Button("Something Else", action: onElse)
                .buttonStyle(GlowButtonStyle(primary: false))
                .accessibilityIdentifier("back.else")
            Button("Not Now", action: onNotNow)
                .buttonStyle(GlowButtonStyle(primary: false))
                .accessibilityIdentifier("back.notNow")
        }
    }
}

extension SyncEngine {
    /// Puts a card from the welcome back on now, and answers with its block's id. Its own block when it
    /// is still planned today, moved here with its id, so the server knows the suggestion it made;
    /// else a new one, marked as only a start: ticking it leaves the rest of the card on its board.
    func putNow(_ item: RestartPayload.Item, in back: WelcomeBack, now: Date) -> String {
        let blocks = (try? container.mainContext.fetch(FetchDescriptor<Block>())) ?? []
        if let id = item.blockId, let own = blocks.first(where: { $0.id == id && $0.state == Block.statePlanned }) {
            // The server takes no move to a time gone by, so it starts with the next minute.
            let start = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.up) * 60)
            let length = own.start.flatMap { from in own.end.map { $0.timeIntervalSince(from) } } ?? TimeInterval(back.minutes * 60)
            perform(.moveBlock(id, start: start, end: min(start.addingTimeInterval(length), back.end)))
            return id
        }
        let known = night.chunks.first { $0.id == item.chunkId }
        let length = known.map { $0.min > 0 ? min($0.min, back.minutes) : back.minutes } ?? back.minutes
        // The kind is only its colour until the server's own row comes.
        let chunk = NightChunk(id: item.chunkId, board: "", code: "", title: item.title, min: length,
                               first: item.firstStep ?? "", kind: known?.kind ?? "study", boardId: known?.boardId)
        let id = UUID().uuidString.lowercased()
        perform(.placeChunk(chunk, blockId: id, day: DayKey.key(for: now), start: back.start, minutes: length, startsCard: true))
        return id
    }
}
