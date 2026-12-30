import AppIntents
import SwiftUI

/// The card's button: it does its work without opening the app, but for Log Set, which needs the numbers.
struct CardButton: View {
    let card: CardState
    let isOver: Bool
    var fills = false

    var body: some View {
        switch card.kind {
        case .paused:
            Button(intent: CardButtonIntent(.done, blockId: card.blockId)) {
                CardPill(title: "Done", symbol: "checkmark", isQuiet: true, fills: fills)
            }
            .buttonStyle(.plain)
        case .block: press(.done, "Done", "checkmark")
        case .due: press(.start, "Start", "play.fill")
        case .steps:
            Button(intent: CardButtonIntent(.next, blockId: card.blockId, step: card.step)) {
                CardPill(title: card.step == card.steps ? "Done" : "Next", symbol: "checkmark", fills: fills)
            }
            .buttonStyle(.plain)
        case .rest:
            if isOver {
                Link(destination: CardLink.log.url) { CardPill(title: "Log Set", symbol: "plus", fills: fills) }
            } else {
                press(.skip, "Skip", nil)
            }
        }
    }

    private func press(_ press: CardPress, _ title: String, _ symbol: String?) -> some View {
        Button(intent: CardButtonIntent(press, blockId: card.blockId)) {
            CardPill(title: title, symbol: symbol, fills: fills)
        }
        .buttonStyle(.plain)
    }
}

/// The words over a card: what it is about, then until when.
struct CardHeading: View {
    let card: CardState
    let isOver: Bool
    /// In the Dynamic Island the camera takes the room for the second part.
    var isShort = false

    private var words: (String, String) {
        let until = "to \(CardTime.clock(card.endsAt))" // in a sentence
        switch card.kind {
        case .block: return isOver ? ("Time Is Up", card.place) : (card.place, until)
        case .steps: return (card.place, until)
        case .paused: return ("Paused", card.place)
        case .rest: return (isOver ? "Rest Is Over" : "Rest", card.place)
        case .due: return (isOver ? "Planned" : "Now", "\(CardTime.clock(card.startedAt)) \(until)")
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            Text(words.0).fontWeight(.semibold).foregroundStyle(CardInk.ink)
            if !isShort { Text(words.1).fontWeight(.medium).foregroundStyle(CardInk.muted) }
        }
        .font(.system(size: 14))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// The number at the top right: the time left, or the step he is on.
struct CardNumber: View {
    let card: CardState
    let isOver: Bool
    let size: CGFloat
    var colour: Color = CardInk.ink

    var body: some View {
        if card.kind == .steps {
            Text("\(card.step) of \(card.steps)")
                .font(.system(size: min(size, 15), weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(colour)
        } else if card.kind == .paused {
            // It stands still, so it is only text.
            Text(CardTime.countdown(card.endsAt.timeIntervalSince(card.pausedAt ?? card.startedAt)))
                .font(.system(size: size, weight: .semibold))
                .monospacedDigit()
                .tracking(-size * 0.03)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(colour)
        } else if card.kind != .due, !isOver {
            CardClock(from: card.startedAt, to: card.endsAt, size: size, colour: colour)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Title, the line under it, the button, and how far along it is. Shared by the Lock Screen and the
/// opened island.
struct CardBody: View {
    let card: CardState
    let isOver: Bool
    let barColour: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if card.kind == .paused || (card.kind == .block && isOver) {
                Text(card.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(CardInk.ink)
                    .lineLimit(2)
                HStack(spacing: 9) {
                    if card.kind == .paused {
                        Button(intent: CardButtonIntent(.resume, blockId: card.blockId)) {
                            CardPill(title: "Resume", symbol: "play.fill", fills: true)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button(intent: CardButtonIntent(.more, blockId: card.blockId)) {
                            CardPill(title: "25 Min", symbol: "plus", isQuiet: true, fills: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("25 minutes more")
                    }
                    CardButton(card: card, isOver: isOver, fills: true)
                }
            } else {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.title)
                            .font(.system(size: card.kind == .steps && card.title.count < 20 ? 20 : (card.title.count > 24 ? 16 : 17), weight: .semibold))
                            .foregroundStyle(CardInk.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                        if let detail = card.detail, !detail.isEmpty {
                            Text(detail)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(CardInk.soft)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 9) {
                        if card.kind == .block, card.canPause == true {
                            Button(intent: CardButtonIntent(.pause, blockId: card.blockId)) {
                                Image(systemName: "pause.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44)
                                    .background(Circle().fill(.white.opacity(0.16)))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Pause")
                        }
                        CardButton(card: card, isOver: isOver)
                    }
                    .fixedSize()
                }
                .frame(minHeight: 44)
                switch card.kind {
                case .steps: CardSteps(done: card.step - 1, count: card.steps, colour: CardInk.colour(card.light, .main))
                // It has not begun, so there is no time gone to show.
                case .due, .paused: EmptyView()
                case .block, .rest: CardTicks(from: card.startedAt, to: card.endsAt, isOver: isOver, colour: barColour)
                }
            }
        }
    }
}

/// The whole card on the Lock Screen. iOS cuts anything over 160 points.
struct LiveCardView: View {
    let card: CardState
    let isOver: Bool

    var body: some View {
        let card = self.card.forLockScreen
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                CardTile(symbol: card.symbol, light: card.light)
                CardHeading(card: card, isOver: isOver)
                Spacer(minLength: 8)
                CardNumber(card: card, isOver: isOver, size: 32)
                    // A clock that counts by itself takes all the width it is given.
                    .frame(maxWidth: 124, alignment: .trailing)
            }
            .frame(height: 36)
            CardBody(card: card, isOver: isOver, barColour: .white)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background { CardLight(light: card.light, level: isOver ? 1.6 : (card.kind == .due ? 0.8 : 1.1)) }
    }
}

/// Clock times and lengths as the app writes them, in London.
enum CardTime {
    static func clock(_ date: Date) -> String { text(date, "HH:mm") }

    /// "Tue 29", "Monday 28 December".
    static func text(_ date: Date, _ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = WidgetDay.calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    /// "24:37", or "1:05:00" from an hour up; "0:00" once there is none left.
    static func countdown(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded(.up))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "45 Min", "1 Hr 20 Min"
    static func length(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) Min" }
        return rest == 0 ? "\(hours) Hr" : "\(hours) Hr \(rest) Min"
    }

    /// "45 Min", "1 Hr 20": where room is short.
    static func short(_ minutes: Int) -> String {
        minutes < 60 || minutes % 60 == 0 ? length(minutes) : "\(minutes / 60) Hr \(minutes % 60)"
    }
}
