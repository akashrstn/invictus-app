import SwiftUI

/// A page opened from You.
enum PlanRoute: Hashable {
    case calendar, specialDays, deadlines, boards, board(String), deleted, settings
}

/// You: what he goes to find rather than what he works from. Today's and the week's goals, the planner's
/// pages, then Settings. A sheet from the round button on Today.
struct YouView: View {
    let onClose: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var path: [PlanRoute]

    /// `start`: the page it opens on, with You behind it.
    init(start: PlanRoute? = nil, onClose: @escaping () -> Void) {
        self.onClose = onClose
        _path = State(initialValue: start.map { [$0] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            YouPage(goals: model.goals,
                    refreshSoon: model.signatureClock?.isWarning(now: AppClock.now()) ?? false,
                    plans: model.planner != nil,
                    onOpen: { path.append($0) },
                    onDone: onClose)
                .navigationTitle("You")
                // The page draws its own heading, like every other screen; the bar comes back with
                // the pages behind it, for its back button.
                .toolbarVisibility(.hidden, for: .navigationBar)
                .navigationDestination(for: PlanRoute.self) { route in
                    page(route)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbarVisibility(.visible, for: .navigationBar)
                }
        }
        .overlay(alignment: .bottom) {
            if !model.undo.toasts.isEmpty {
                UndoStack(center: model.undo)
                    .padding(Tokens.Space.s4)
                    .transition(reduceMotion ? .opacity : .offset(y: 12).combined(with: .opacity))
            }
        }
        .animation(Motion.settle(reduceMotion), value: model.undo.toasts)
        .animation(Motion.settle(reduceMotion), value: model.undo.isOpen)
        // Asks for fresh minutes when the page opens and after each sync while it is open. One that
        // comes seconds after the last answer waits instead of being skipped, so a block ticked
        // just before still moves its goal.
        .task(id: model.lastSyncedAt) { await model.goals.refreshWhenDue() }
    }

    @ViewBuilder
    private func page(_ route: PlanRoute) -> some View {
        if route == .settings {
            SettingsScreen()
        } else if let planner = model.planner {
            switch route {
            case .calendar: CalendarPage(planner: planner) { path.append(.specialDays) }
            case .specialDays: SpecialDaysPage(planner: planner)
            case .deadlines: DeadlinesPage(planner: planner)
            case .boards: BoardsPage(planner: planner) { path.append(.board($0.id)) }
            case .board(let id): BoardPage(planner: planner, boardId: id)
            case .deleted: DeletedPage()
            case .settings: EmptyView()
            }
        }
    }
}

/// The page itself, apart from the navigation around it (a snapshot cannot draw that).
struct YouPage: View {
    let goals: GoalsStore
    /// The app's signature runs out soon: the reason for the dot on the button.
    let refreshSoon: Bool
    /// The server sends the planner's own pages.
    var plans = false
    var onOpen: (PlanRoute) -> Void = { _ in }
    var onDone: () -> Void = {}

    @Environment(\.colorScheme) private var scheme

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s6) {
                header
                GoalsView(store: goals)
                rows
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s2)
            .padding(.bottom, Tokens.Space.s6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(palette.paper.ignoresSafeArea())
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("You")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.you")
            Spacer()
            Button("Done", action: onDone)
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.ink)
                .buttonStyle(TextButtonStyle())
                .accessibilityIdentifier("you.done")
        }
    }

    private var rows: some View {
        VStack(spacing: Tokens.Space.s2) {
            if plans {
                ChoiceRow(title: "Calendar", value: "", symbol: "calendar", id: "you.calendar") { onOpen(.calendar) }
                ChoiceRow(title: "Special Days", value: "", symbol: "gift", id: "you.specialDays") { onOpen(.specialDays) }
                ChoiceRow(title: "Deadlines", value: "", symbol: "flag", id: "you.deadlines") { onOpen(.deadlines) }
                ChoiceRow(title: "Boards", value: "", symbol: "square.stack", id: "you.boards") { onOpen(.boards) }
                ChoiceRow(title: "Recently Deleted", value: "", symbol: "trash", id: "you.deleted") { onOpen(.deleted) }
            }
            ChoiceRow(title: "Settings", value: refreshSoon ? "Refresh Soon" : "", symbol: "gearshape",
                      id: "gear") { onOpen(.settings) }
        }
    }
}
