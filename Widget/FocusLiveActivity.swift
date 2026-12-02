import ActivityKit
import WidgetKit
import SwiftUI

/// Colours the extension uses (it does not see the app's tokens): the dark paper and ink.
enum WidgetInk {
    static let paper = SharedColor.color(hex: "#1B1918")
    static let ink = SharedColor.color(hex: "#EFEBE6")
    static let muted = SharedColor.color(hex: "#A39B92")
}

/// The focus timer on the lock screen and in the Dynamic Island. No buttons: Done from here
/// would need an App Intent running in the app's process, left out to keep the build simple;
/// a tap opens the app, where the timer screen is showing.
struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            FocusLockScreenView(state: context.state)
                .activityBackgroundTint(WidgetInk.paper)
                .activitySystemActionForegroundColor(WidgetInk.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Circle()
                        .fill(SharedColor.color(hex: context.state.areaHex))
                        .frame(width: 14, height: 14)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FocusTimeLeft(state: context.state, size: 20)
                        .frame(maxWidth: 90)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let step = context.state.firstStep, !step.isEmpty {
                        Text(step)
                            .font(.system(size: 14))
                            .foregroundStyle(WidgetInk.muted)
                            .lineLimit(2)
                    }
                }
            } compactLeading: {
                Circle()
                    .fill(SharedColor.color(hex: context.state.areaHex))
                    .frame(width: 10, height: 10)
            } compactTrailing: {
                FocusTimeLeft(state: context.state, size: 14)
                    .frame(maxWidth: 52)
            } minimal: {
                Circle()
                    .fill(SharedColor.color(hex: context.state.areaHex))
                    .frame(width: 10, height: 10)
            }
            .keylineTint(SharedColor.color(hex: context.state.areaHex))
        }
    }
}

/// The time left, counting down by itself (a Live Activity cannot run code to redraw).
struct FocusTimeLeft: View {
    let state: FocusActivityAttributes.ContentState
    let size: CGFloat

    var body: some View {
        Text(timerInterval: FocusTimeLeft.range(state), countsDown: true)
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .foregroundStyle(WidgetInk.ink)
    }

    /// Start to end, never backwards.
    static func range(_ state: FocusActivityAttributes.ContentState) -> ClosedRange<Date> {
        let lower = min(state.startedAt, state.endsAt)
        return lower...state.endsAt
    }
}

/// Lock screen: the first step leads, the title under it, then a draining bar in the area
/// colour and the time left in 29 pt display type.
struct FocusLockScreenView: View {
    let state: FocusActivityAttributes.ContentState

    var body: some View {
        let colour = SharedColor.color(hex: state.areaHex)
        VStack(alignment: .leading, spacing: 8) {
            if let step = state.firstStep, !step.isEmpty {
                Text(step)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(WidgetInk.ink)
                    .lineLimit(2)
                Text(state.title)
                    .font(.system(size: 14))
                    .foregroundStyle(WidgetInk.muted)
                    .lineLimit(1)
            } else {
                Text(state.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(WidgetInk.ink)
                    .lineLimit(2)
            }
            HStack(alignment: .center, spacing: 12) {
                ProgressView(timerInterval: FocusTimeLeft.range(state), countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(colour)
                FocusTimeLeft(state: state, size: 29)
                    .frame(width: 110, alignment: .trailing)
            }
        }
        .padding(16)
    }
}
