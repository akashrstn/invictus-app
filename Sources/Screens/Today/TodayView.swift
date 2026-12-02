import SwiftUI
import SwiftData

/// Today. For now the header (the date and the gear), the search stub that pulls down from the
/// top, and one quiet line; the day itself fills in next (N3 task 6).
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Query private var blocks: [Block]

    @State private var showingSettings = false
    @State private var showingSearch = false

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        let now = Date()
        let dayKey = DayKey.key(for: now)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                if showingSearch {
                    SearchStub()
                }
                header(dayKey: dayKey, warning: model.signatureClock?.isWarning(now: now) ?? false)
                Text(summary(dayKey: dayKey))
                    .font(.system(size: Tokens.Text.md))
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("today.summary")
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s3)
            // Room for the floating tab bar and the +.
            .padding(.bottom, 160)
        }
        .refreshable {
            showingSearch = true
            await model.refresh()
        }
        .background(palette.paper.ignoresSafeArea())
        .sheet(isPresented: $showingSettings) {
            SettingsScreen()
                .environment(model)
                .presentationDragIndicator(.visible)
        }
    }

    private func header(dayKey: String, warning: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s3) {
            Text(TodayView.title(dayKey: dayKey))
                .font(.display(Tokens.Text.xxxl))
                .foregroundStyle(palette.ink)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.today")
            Spacer(minLength: 0)
            GearButton(warning: warning) { showingSettings = true }
        }
    }

    private func summary(dayKey: String) -> String {
        let today = blocks.filter { $0.day == dayKey }
        if today.isEmpty { return "No plan for today yet" }
        let done = today.filter { $0.isFinished }.count
        return "\(today.count) blocks today, \(done) done"
    }

    /// "Wednesday 2 December" for a day key.
    static func title(dayKey: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = DayKey.timeZone
        formatter.dateFormat = "EEEE d MMMM"
        guard let noon = DayKey.date(day: dayKey, hour: 12, minute: 0) else { return dayKey }
        return formatter.string(from: noon)
    }
}

/// The gear to Settings, with a crimson dot when the app's signature runs out soon.
struct GearButton: View {
    let warning: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(palette.ink)
                .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                .overlay(alignment: .topTrailing) {
                    if warning {
                        Circle()
                            .fill(Tokens.warning)
                            .frame(width: 10, height: 10)
                            .offset(x: -6, y: 6)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(warning ? "Settings, the app needs refreshing soon" : "Settings")
        .accessibilityIdentifier("gear")
    }
}

/// Search pulls down from the top. A disabled field until search arrives.
struct SearchStub: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s2) {
            Image(systemName: "magnifyingglass")
            Text("Search comes in a later update")
            Spacer()
        }
        .font(.system(size: Tokens.Text.md))
        .foregroundStyle(palette.muted)
        .padding(.horizontal, Tokens.Space.s4)
        .frame(minHeight: Tokens.Size.target)
        .background(Capsule().fill(palette.paper3))
        .opacity(Tokens.Alpha.disabled)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search.stub")
    }
}
