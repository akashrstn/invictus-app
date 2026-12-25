import SwiftUI

/// The Money tab (N14, pick 15B): this month's spending on top with when it was updated, then bills
/// and pay on a timeline, late pay first. Accounts opens the accounts page: spending per account,
/// the LISA figure, and spending by category as ink bars. Cached totals only; the figures show
/// with no signal, with how old they are.
///
/// With a Starling token on the server the top figure is the Starling balance and the Spaces
/// follow it; without one the top figure is this month's spending, as before.
struct MoneyView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingAccounts = false

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ZStack {
            let accounts = showingAccounts ? model.money.payload : nil
            MoneyTimelinePage(store: model.money) {
                withAnimation(Motion.screen(reduceMotion)) { showingAccounts = true }
            }
            .covered(accounts != nil)
            if let accounts {
                MoneyAccountsPage(payload: accounts) {
                    withAnimation(Motion.screen(reduceMotion)) { showingAccounts = false }
                }
                .pushedScreen(paper: palette.paper, isTop: true) { showingAccounts = false }
                .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                .zIndex(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
        // Each sync (and the first one at launch) asks for fresh totals, at most once a minute.
        .task(id: model.lastSyncedAt) { await model.money.refreshWhenDue() }
    }
}

// MARK: - The timeline

struct MoneyTimelinePage: View {
    let store: MoneyStore
    let openAccounts: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                if let payload = store.payload {
                    header(payload, palette: palette)
                    spaces(payload, palette: palette)
                    timeline(payload, palette: palette)
                } else {
                    Text("Money")
                        .scaledDisplay(Tokens.Text.xxxl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.money")
                    Text(store.lastFailed ? "Could not reach the server. Money figures show after the next sync."
                                          : "Money figures show after the first sync.")
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("money.empty")
                    if store.lastFailed {
                        Button("Try Again") { Task { await store.refresh(force: true) } }
                            .buttonStyle(PillButtonStyle(primary: false))
                            .accessibilityIdentifier("money.retry")
                    }
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s5)
            .padding(.bottom, 160)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .statusBarPaper(palette.paper)
        // In a task of its own: SwiftUI cancels the pull's task when the list redraws.
        .refreshable { await Task { await store.refresh(force: true) }.value }
    }

    @ViewBuilder
    private func header(_ payload: MoneyPayload, palette: Tokens.Palette) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            let lead = MoneyTimelinePage.lead(payload)
            Text(lead.label)
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("screen.money")
            HStack(alignment: .center, spacing: Tokens.Space.s3) {
                Text(lead.figure)
                    .scaledDisplay(Tokens.Text.hero)
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityIdentifier("money.total")
                Spacer(minLength: Tokens.Space.s2)
                Button(action: openAccounts) {
                    Text("Accounts")
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .padding(.horizontal, Tokens.Space.s4)
                        .frame(minHeight: Tokens.Size.control)
                        .background(Capsule().fill(palette.ink.opacity(Tokens.Alpha.wash)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("money.accounts")
            }
            Text(updatedLine(payload))
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("money.updated")
        }
    }

    /// What the screen leads with: the bank balance when the server can read it (his ask, 6 Dec),
    /// else the month's spending.
    static func lead(_ payload: MoneyPayload) -> (label: String, figure: String) {
        if let balance = payload.balance { return ("Starling Balance", MoneyFormat.pounds(balance.pence)) }
        return ("Spent in \(MoneyFormat.month(payload.month))", MoneyFormat.pounds(payload.spentPence))
    }

    /// Under the figure: with a balance on top, the month's spending moves down here.
    static func detail(_ payload: MoneyPayload) -> [String] {
        var parts: [String] = []
        if payload.balance != nil {
            parts.append("\(MoneyFormat.pounds(payload.spentPence)) Spent in \(MoneyFormat.month(payload.month))")
        }
        parts.append("\(MoneyFormat.pounds(payload.inPence)) In")
        return parts
    }

    /// "Saved £50 · up £12 in 30 days": the savings Spaces together, and the change since the
    /// oldest day the server kept in the last 30 (no change line until there are two days).
    static func savedLine(_ payload: MoneyPayload, today: String) -> String? {
        guard let last = payload.saved.last else { return nil }
        var line = "Saved \(MoneyFormat.pounds(last.pence))"
        let from = MoneyFormat.dayString(daysBefore: 30, today: today)
        if let first = payload.saved.first(where: { $0.day >= from }), first.day < last.day {
            let change = last.pence - first.pence
            let days = MoneyFormat.daysBetween(first.day, last.day) ?? 0
            line += change >= 0 ? " · Up \(MoneyFormat.pounds(change)) in \(days) Days"
                                : " · Down \(MoneyFormat.pounds(-change)) in \(days) Days"
        }
        return line
    }

    /// "£50 of £200" for a goal with a target, else the amount.
    static func spaceFigure(_ space: MoneyPayload.Space) -> String {
        if let target = space.targetPence, target > 0 {
            return "\(MoneyFormat.pounds(space.pence)) of \(MoneyFormat.pounds(target))"
        }
        return MoneyFormat.pounds(space.pence)
    }

    @ViewBuilder
    private func spaces(_ payload: MoneyPayload, palette: Tokens.Palette) -> some View {
        if let items = payload.spaces?.items, !items.isEmpty {
            VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                Text("Spaces")
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                if let line = MoneyTimelinePage.savedLine(payload, today: MoneyFormat.today(AppClock.now())) {
                    Text(line)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("money.saved")
                }
                if let old = MoneyFormat.lastRead(payload.spaces?.at, fetchedAt: store.fetchedAt, now: AppClock.now()) {
                    Text("Spaces \(old)")
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("money.spaces.read")
                }
                ForEach(Array(items.enumerated()), id: \.offset) { index, space in
                    HStack(spacing: Tokens.Space.s2) {
                        Text(space.name)
                            .scaledFont(Tokens.Text.md, weight: .semibold)
                            .foregroundStyle(palette.ink)
                            .lineLimit(2)
                        Spacer(minLength: Tokens.Space.s1)
                        Text(MoneyTimelinePage.spaceFigure(space))
                            .scaledDisplay(Tokens.Text.md, weight: .semibold)
                            .foregroundStyle(palette.ink)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, Tokens.Space.s4)
                    .padding(.vertical, Tokens.Space.s2)
                    .frame(maxWidth: .infinity, minHeight: Tokens.Size.control + 8)
                    .card(fill: palette.paper3)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("money.space.\(index)")
                }
            }
            .padding(.top, Tokens.Space.s2)
        }
    }

    private func updatedLine(_ payload: MoneyPayload) -> String {
        var parts = MoneyTimelinePage.detail(payload)
        if let old = MoneyFormat.lastRead(payload.balance?.at, fetchedAt: store.fetchedAt, now: AppClock.now()) {
            // The server's own reading is older than this fetch: its time is the true one.
            parts.append("Balance \(old)")
        } else if let at = store.fetchedAt {
            parts.append(MoneyFormat.updated(at, now: AppClock.now()))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func timeline(_ payload: MoneyPayload, palette: Tokens.Palette) -> some View {
        let items = MoneyTimeline.items(payload, today: MoneyFormat.today(AppClock.now()))
        if items.isEmpty {
            Text("No bills or pay in the next two weeks.")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
                .padding(.top, Tokens.Space.s2)
        } else {
            VStack(spacing: Tokens.Space.s2) {
                ForEach(items) { item in
                    MoneyTimelineRow(item: item)
                }
            }
            .padding(.top, Tokens.Space.s2)
        }
    }
}

/// A dated chip on the left and a neutral block on the right: name and signed sum. At the largest
/// text sizes the date goes above the name and the sum below it.
struct MoneyTimelineRow: View {
    let item: MoneyTimelineItem
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var chipColumn: CGFloat = 118

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let stacked = typeSize.isAccessibilitySize
        let row = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.s1))
            : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        let words = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.s1))
            : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        row {
            chip(palette)
                .frame(minWidth: stacked ? 0 : chipColumn, alignment: .leading)
            words {
                Text(item.title)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .lineLimit(stacked ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if !stacked { Spacer(minLength: Tokens.Space.s1) }
                if let pence = item.amountPence {
                    Text(MoneyFormat.pounds(pence, signed: true))
                        .scaledDisplay(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s2)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.control + 8, alignment: .leading)
            .card(fill: palette.paper3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money.row.\(item.id)")
    }

    @ViewBuilder
    private func chip(_ palette: Tokens.Palette) -> some View {
        if item.warns {
            WarningChip(text: item.chip)
                .lineLimit(1)
                .fixedSize()
        } else {
            Text(item.chip)
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Tokens.Space.s2)
                .padding(.vertical, Tokens.Space.s1)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip).fill(palette.paper3))
        }
    }
}

// MARK: - The accounts page

struct MoneyAccountsPage: View {
    let payload: MoneyPayload
    let back: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                Button(action: back) {
                    HStack(spacing: Tokens.Space.s1) {
                        Image(systemName: "chevron.left")
                        Text("Money")
                    }
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .frame(minHeight: Tokens.Size.target)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("money.back")

                HStack(alignment: .firstTextBaseline) {
                    Text("Accounts")
                        .scaledDisplay(Tokens.Text.xxl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.money.accounts")
                    Spacer()
                    Text(MoneyFormat.pounds(payload.byAccount.reduce(0) { $0 + $1.spentPence }))
                        .scaledDisplay(Tokens.Text.xl)
                        .foregroundStyle(palette.ink)
                }
                Text("Spent This Month, by Account")
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .padding(.top, -Tokens.Space.s3)

                card(palette) {
                    if payload.byAccount.isEmpty {
                        row(palette, title: "Nothing Spent Yet", detail: nil, amount: nil)
                    }
                    ForEach(Array(payload.byAccount.enumerated()), id: \.offset) { index, account in
                        if index > 0 { divider(palette) }
                        row(palette, title: account.name, detail: nil, amount: MoneyFormat.pounds(account.spentPence))
                    }
                }
                // Savings, not spending: a card of its own, outside the total above.
                if let lisa = payload.lisa {
                    card(palette) {
                        row(palette, title: "LISA", detail: "Typed in by Hand, As of \(MoneyFormat.firstOfMonth(lisa.month))",
                            amount: MoneyFormat.pounds(lisa.amountPence))
                            .accessibilityIdentifier("money.lisa")
                    }
                }

                HStack(alignment: .firstTextBaseline) {
                    Text("Spent in \(MoneyFormat.month(payload.month))")
                        .scaledDisplay(Tokens.Text.lg, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(MoneyFormat.pounds(payload.spentPence))
                        .scaledDisplay(Tokens.Text.lg)
                        .foregroundStyle(palette.ink)
                }
                .padding(.top, Tokens.Space.s2)

                card(palette) {
                    if payload.byCategory.isEmpty {
                        row(palette, title: "Nothing Spent Yet", detail: nil, amount: nil)
                    }
                    let most = max(1, payload.byCategory.map(\.spentPence).max() ?? 1)
                    ForEach(payload.byCategory, id: \.category) { item in
                        CategoryBarRow(name: MoneyFormat.category(item.category), pence: item.spentPence,
                                       share: Double(item.spentPence) / Double(most), muted: item.category == "unknown")
                    }
                }
                .accessibilityIdentifier("money.categories")
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s2)
            .padding(.bottom, 160)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .statusBarPaper(palette.paper)
    }

    private func card<Content: View>(_ palette: Tokens.Palette, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s1)
            .card(fill: palette.paper3)
    }

    private func divider(_ palette: Tokens.Palette) -> some View {
        Rectangle().fill(palette.ink.opacity(Tokens.Alpha.rule)).frame(height: 1)
    }

    private func row(_ palette: Tokens.Palette, title: String, detail: String?, amount: String?) -> some View {
        HStack(alignment: .center, spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                if let detail {
                    Text(detail)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                }
            }
            Spacer(minLength: Tokens.Space.s2)
            if let amount {
                Text(amount)
                    .scaledDisplay(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
            }
        }
        .frame(minHeight: Tokens.Size.control)
        .padding(.vertical, Tokens.Space.s1)
        .accessibilityElement(children: .combine)
    }
}

/// A category, an ink bar to scale (the longest is full width) and its sum. No colour key.
struct CategoryBarRow: View {
    let name: String
    let pence: Int
    let share: Double
    let muted: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Room for "Entertainment", and it grows with the text.
    @ScaledMetric(relativeTo: .body) private var nameWidth: CGFloat = 124

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Group {
            if typeSize > .xLarge {
                // Beside so wide a name there is no room left for the bar.
                VStack(alignment: .leading, spacing: 0) {
                    label(palette)
                    amount(palette)
                }
                .padding(.vertical, Tokens.Space.s1)
            } else {
                HStack(spacing: Tokens.Space.s3) {
                    label(palette)
                        .lineLimit(2)
                        .frame(width: nameWidth, alignment: .leading)
                    amount(palette)
                }
            }
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }

    private func label(_ palette: Tokens.Palette) -> some View {
        Text(name)
            .scaledFont(Tokens.Text.md)
            .foregroundStyle(muted ? palette.muted : palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func amount(_ palette: Tokens.Palette) -> some View {
        HStack(spacing: Tokens.Space.s3) {
            GeometryReader { geo in
                Capsule()
                    .fill(muted ? palette.muted : palette.ink)
                    .frame(width: max(8, geo.size.width * min(1, max(0, share))), height: 10)
                    .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 20)
            .accessibilityHidden(true)
            Text(MoneyFormat.pounds(pence))
                .scaledDisplay(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .frame(minWidth: 56, alignment: .trailing)
        }
    }
}
