import AppIntents
import SwiftUI
import WidgetKit

/// The four widgets with a picture or a bar of their own. All read the one snapshot the app writes.
enum VividWidget: String, CaseIterable {
    case stretch, freeAt, nextUp, bloom
}

enum WidgetPicture {
    /// The flower's stages, closed bud to fully open.
    static let blooms = 8

    static let night = SharedColor.color(hex: "#05030F")

    /// Keeps the words on the left easy to read beside the figure on the right.
    static var sideShade: some View {
        LinearGradient(colors: [night.opacity(0.8), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.66, y: 0.5))
    }

    static func bloom(done: Int, of total: Int) -> String {
        guard total > 0 else { return "widget-bloom-0" }
        return "widget-bloom-\(Int((Double(min(done, total)) / Double(total) * Double(blooms - 1)).rounded(.down)))"
    }

    @ViewBuilder
    static func view(_ name: String) -> some View {
        if let path = Bundle.main.path(forResource: name, ofType: "jpg"), let image = UIImage(contentsOfFile: path) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            CardInk.card
        }
    }
}

extension WidgetSnapshot {
    /// When his last block ends today, routines and meals aside, and how many are left. Nil: none.
    func freeAt(_ date: Date) -> (time: Date, blocks: Int)? {
        let work = left(at: date).filter { !["Routine", "Meal"].contains($0.place ?? "") }
        guard let end = work.map({ max($0.end, date) }).max() else { return nil }
        return (end, work.count)
    }

    /// One part of the day's bar: a block, or the free time between two (`hex` nil).
    struct Part: Equatable {
        var start: Date
        var end: Date
        var hex: String?
        func gone(at date: Date) -> Double {
            min(1, max(0, date.timeIntervalSince(start) / max(1, end.timeIntervalSince(start))))
        }
    }

    /// The day without overlaps. A gap of a quarter of an hour or more is its own part.
    func parts() -> [Part] {
        var parts: [Part] = []
        for span in (ruler ?? []).sorted(by: { $0.start < $1.start }) {
            let from = max(span.start, parts.last?.end ?? span.start)
            guard span.end > from else { continue }
            if let last = parts.last, from.timeIntervalSince(last.end) >= WidgetSnapshot.shortestGap {
                parts.append(Part(start: last.end, end: from, hex: nil))
            }
            parts.append(Part(start: from, end: span.end, hex: span.hex))
        }
        return parts
    }

    /// Minutes of blocks still to go.
    func minutesLeft(at date: Date) -> Int {
        let seconds = parts().filter { $0.hex != nil }.reduce(0.0) { $0 + max(0, $1.end.timeIntervalSince(max(date, $1.start))) }
        return Int((seconds / 60).rounded(.up))
    }
}

struct VividWidgetView: View {
    let kind: VividWidget
    let snapshot: WidgetSnapshot?
    let date: Date

    var body: some View {
        Group {
            if let snapshot {
                switch kind {
                case .stretch: stretch(snapshot)
                case .freeAt: freeAt(snapshot)
                case .nextUp: nextUp(snapshot)
                case .bloom: bloom(snapshot)
                }
            } else {
                words("Open Invictus to load your day.", size: 15, lines: 3)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    static func background(_ kind: VividWidget, _ snapshot: WidgetSnapshot?) -> some View {
        switch kind {
        case .stretch:
            ZStack {
                SharedColor.color(hex: "#070717")
                EllipticalGradient(colors: [SharedColor.color(hex: "#3B1A9E"), SharedColor.color(hex: "#150B45"), .clear],
                                   center: UnitPoint(x: 0.6, y: 1.15), startRadiusFraction: 0, endRadiusFraction: 1.1)
            }
        case .freeAt:
            WidgetPicture.view("widget-tide").overlay(WidgetPicture.sideShade)
        case .nextUp:
            WidgetPicture.view("widget-spring").overlay(shade)
        case .bloom:
            WidgetPicture.view(WidgetPicture.bloom(done: snapshot?.done ?? 0, of: snapshot?.ruler?.count ?? 0)).overlay(shade)
        }
    }

    /// Keeps the words at the top easy to read on any picture.
    private static var shade: some View {
        LinearGradient(colors: [WidgetPicture.night.opacity(0.75), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.62, y: 0.7))
    }

    // MARK: - The four

    private func stretch(_ snapshot: WidgetSnapshot) -> some View {
        let parts = snapshot.parts(), minutes = snapshot.minutesLeft(at: date), shown = snapshot.shown(at: date)
        return VStack(alignment: .leading, spacing: 13) {
            HStack {
                words("Today", size: 15)
                Spacer(minLength: 8)
                words(minutes == 0 ? "All Done" : "\(CardTime.length(minutes)) Left", size: 15)
                    .foregroundStyle(SharedColor.color(hex: "#7DF5E4"))
            }
            if parts.isEmpty {
                Spacer(minLength: 0)
            } else {
                StretchBar(parts: parts, date: date)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                words((shown.now ?? shown.next)?.title ?? "Nothing More Today", size: 15)
                Spacer(minLength: 8)
                if let next = shown.now == nil ? nil : shown.next, DayWidgetView.isToday(next, at: date) {
                    words("Then \(CardTime.clock(next.start))", size: 13).opacity(0.75)
                }
            }
        }
    }

    private func freeAt(_ snapshot: WidgetSnapshot) -> some View {
        let free = snapshot.freeAt(date)
        return VStack(alignment: .leading, spacing: 3) {
            Text(free.map { "Free at \(CardTime.clock($0.time))" } ?? (snapshot.knowsDay(of: date) ? "Free Now" : "Open Invictus"))
                .font(.system(size: 28, weight: .bold)).tracking(-0.8).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            // Two lines, so that the figure on the right stays clear.
            words(free.map { $0.blocks == 1 ? "One block to go, then the time is yours." : "\($0.blocks) blocks to go, then the time is yours." }
                  ?? (snapshot.knowsDay(of: date) ? "The rest of today is yours." : "It has not seen today yet."), size: 14, lines: 2)
                .frame(maxWidth: 180, alignment: .leading)
        }
        .shadow(color: .black.opacity(0.35), radius: 6)
    }

    private func nextUp(_ snapshot: WidgetSnapshot) -> some View {
        let shown = snapshot.shown(at: date), next = shown.next.flatMap { DayWidgetView.isToday($0, at: date) ? $0 : nil }
        return VStack(alignment: .leading, spacing: 2) {
            words(next == nil ? "Nothing More Today" : "Next Up", size: 13).opacity(0.85)
            if let next {
                words(next.title, size: 16, lines: 2)
                Spacer(minLength: 0)
                if let id = next.id, next.start.timeIntervalSince(date) < 2 * 3600 {
                    Button(intent: CardButtonIntent(.start, blockId: id)) {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill").font(.system(size: 11, weight: .bold))
                            Text(CardTime.length(max(1, Int(next.end.timeIntervalSince(next.start) / 60)))).monospacedDigit()
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CardInk.button)
                        .padding(.horizontal, 14).frame(height: 34)
                        .background(Capsule().fill(.white))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Start \(next.title)")
                } else {
                    words("at \(CardTime.clock(next.start))", size: 14) // in a sentence
                }
            }
        }
        .shadow(color: .black.opacity(0.3), radius: 5)
    }

    private func bloom(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(snapshot.done ?? 0) of \(snapshot.ruler?.count ?? 0)")
                .font(.system(size: 22, weight: .bold)).tracking(-0.5).monospacedDigit()
            words("Done Today", size: 13).opacity(0.9)
        }
        .shadow(color: .black.opacity(0.35), radius: 5)
        .accessibilityElement(children: .combine)
    }

    private func words(_ text: String, size: CGFloat, lines: Int = 1) -> some View {
        Text(text).font(.system(size: size, weight: .semibold)).monospacedDigit().lineLimit(lines).minimumScaleFactor(0.85)
    }
}

/// The whole day as one bar. What is over is full, the block on now fills by itself, the rest waits dim.
struct StretchBar: View {
    let parts: [WidgetSnapshot.Part]
    let date: Date
    private static let gap: CGFloat = 3

    var body: some View {
        GeometryReader { space in
            let total = parts.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
            let room = space.size.width - StretchBar.gap * CGFloat(parts.count - 1)
            HStack(spacing: StretchBar.gap) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    piece(part, height: space.size.height)
                        .frame(width: max(3, room * part.end.timeIntervalSince(part.start) / max(1, total)))
                }
            }
            .frame(width: space.size.width, alignment: .leading)
            .clipped()
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func piece(_ part: WidgetSnapshot.Part, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous), gone = part.gone(at: date)
        if let hex = part.hex {
            let colour = SharedColor.color(hex: hex)
            ZStack {
                colour.opacity(0.24)
                if gone >= 1 {
                    colour
                } else if gone > 0 {
                    // iOS moves its own bar by itself; it is 4 points high.
                    ProgressView(timerInterval: part.start...part.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.linear).tint(colour).scaleEffect(x: 1, y: height / 3)
                }
                LinearGradient(colors: [.white.opacity(gone > 0 ? 0.38 : 0.08), .clear], startPoint: .top, endPoint: .center)
            }
            .clipShape(shape)
            .overlay { if gone > 0, gone < 1 { shape.strokeBorder(.white, lineWidth: 2) } }
        } else {
            shape.strokeBorder(.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
    }
}
