import SwiftUI

/// Place a chunk (design pick 8B): tomorrow in miniature, 07:00 to 22:00, with what is already
/// there and the free gaps between. A free gap is one dashed block that is itself the button;
/// the chunk is drawn at its true size, and once a gap is chosen the chunk sits at its start,
/// outlined and marked "Here". "Place here" sends the pick with the slot; "Any time" without one.
struct PlaceChunkSheet: View {
    let chunk: NightChunk
    let day: String
    let busy: [NightSlots.Busy]
    var onPlace: (Int?) -> Void = { _ in }
    var onCancel: () -> Void = {}

    /// Points per minute in the miniature.
    static let scale: CGFloat = 0.6

    @State private var chosen: Int?
    @Environment(\.colorScheme) private var scheme

    init(chunk: NightChunk, day: String, busy: [NightSlots.Busy], chosen: Int? = nil,
         onPlace: @escaping (Int?) -> Void = { _ in }, onCancel: @escaping () -> Void = {}) {
        self.chunk = chunk
        self.day = day
        self.busy = busy
        self.onPlace = onPlace
        self.onCancel = onCancel
        _chosen = State(initialValue: chosen)
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Place the chunk")
                        .font(.display(Tokens.Text.xl))
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.place")
                    Text("\(chunk.title), \(chunk.min) min")
                        .font(.system(size: Tokens.Text.sm, weight: .semibold))
                        .foregroundStyle(palette.muted)
                }
                Spacer(minLength: 0)
                Button("Cancel", action: onCancel)
                    .font(.system(size: Tokens.Text.md, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                    .accessibilityIdentifier("place.cancel")
            }

            ScreenScroll {
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    ForEach(NightSlots.rows(busy: busy)) { row in
                        switch row {
                        case .busy(let item): busyRow(item)
                        case .gap(let gap): gapRow(gap)
                        }
                    }
                }
                .padding(.vertical, Tokens.Space.s2)
            }

            VStack(spacing: Tokens.Space.s2) {
                Button(chosen.map { "Place at \(NightSlots.clock($0))" } ?? "Pick a free gap") {
                    if let chosen { onPlace(chosen) }
                }
                .buttonStyle(PillButtonStyle())
                .disabled(chosen == nil)
                .accessibilityIdentifier("place.confirm")
                Button("Any time tomorrow") { onPlace(nil) }
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("place.anytime")
            }
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
    }

    private func height(_ minutes: Int, least: CGFloat) -> CGFloat {
        max(least, CGFloat(minutes) * PlaceChunkSheet.scale)
    }

    private func timeLabel(_ start: Int, _ end: Int) -> String {
        "\(NightSlots.clock(start)) to \(NightSlots.clock(end))"
    }

    private func busyRow(_ item: NightSlots.Busy) -> some View {
        HStack(alignment: .top, spacing: Tokens.Space.s2) {
            Text(NightSlots.clock(item.start))
                .font(.system(size: Tokens.Text.xs, weight: .medium).monospacedDigit())
                .foregroundStyle(palette.muted)
                .frame(width: 40, alignment: .leading)
            HStack {
                Text(item.title)
                    .font(.system(size: Tokens.Text.sm, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(timeLabel(item.start, item.end))
                    .font(.system(size: Tokens.Text.xs).monospacedDigit())
            }
            .foregroundStyle(item.area.ink(palette))
            .padding(.horizontal, Tokens.Space.s3)
            .padding(.vertical, Tokens.Space.s1)
            .frame(maxWidth: .infinity, minHeight: height(item.end - item.start, least: 28), alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous).fill(item.area.fill(palette)))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("place.busy.\(item.id)")
    }

    @ViewBuilder
    private func gapRow(_ gap: NightSlots.Gap) -> some View {
        let fits = gap.fits(chunk.min)
        HStack(alignment: .top, spacing: Tokens.Space.s2) {
            Text(NightSlots.clock(gap.start))
                .font(.system(size: Tokens.Text.xs, weight: .medium).monospacedDigit())
                .foregroundStyle(palette.muted)
                .frame(width: 40, alignment: .leading)
            if chosen == gap.start && fits {
                VStack(spacing: Tokens.Space.s1) {
                    here(gap)
                    if gap.minutes - chunk.min > 0 {
                        dashed(height: height(gap.minutes - chunk.min, least: 20), label: nil)
                    }
                }
            } else {
                Button {
                    chosen = gap.start
                } label: {
                    dashed(height: height(gap.minutes, least: fits ? Tokens.Size.target : 28),
                           label: fits ? "Free, \(timeLabel(gap.start, gap.end))" : "Too short, \(timeLabel(gap.start, gap.end))")
                }
                .buttonStyle(.plain)
                .disabled(!fits)
                .opacity(fits ? 1 : Tokens.Alpha.disabled)
                .accessibilityLabel(fits ? "Free from \(timeLabel(gap.start, gap.end))" : "Too short")
                .accessibilityIdentifier("place.gap.\(NightSlots.clock(gap.start))")
            }
        }
    }

    /// The chunk at its true size in the chosen gap, outlined, marked "Here".
    private func here(_ gap: NightSlots.Gap) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Here")
                .font(.system(size: Tokens.Text.xs, weight: .heavy))
                .textCase(.uppercase)
            Text("\(chunk.title), \(timeLabel(gap.start, gap.start + chunk.min))")
                .font(.system(size: Tokens.Text.sm, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(palette.ink)
        .padding(.horizontal, Tokens.Space.s3)
        .padding(.vertical, Tokens.Space.s1)
        .frame(maxWidth: .infinity, minHeight: height(chunk.min, least: 40), alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
            .fill(chunk.area.fill(palette).opacity(Tokens.Alpha.tag)))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
            .stroke(chunk.area.fill(palette), lineWidth: 2.5))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("place.here")
    }

    private func dashed(height: CGFloat, label: String?) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
                .stroke(palette.muted, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            if let label {
                Text(label)
                    .font(.system(size: Tokens.Text.sm, weight: .medium))
                    .foregroundStyle(palette.muted)
                    .padding(.horizontal, Tokens.Space.s3)
                    .padding(.vertical, Tokens.Space.s1 + 2)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .contentShape(Rectangle())
    }
}
