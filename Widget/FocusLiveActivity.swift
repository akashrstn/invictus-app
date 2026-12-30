import ActivityKit
import SwiftUI
import WidgetKit

/// The card on the Lock Screen and in the Dynamic Island: a running block, a routine's steps, a gym
/// rest, or a block whose time has come (CardState). Its look is in Shared/LiveCardViews.swift.
struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            LiveCardView(card: context.state, isOver: FocusLiveActivity.isOver(context))
                .activityBackgroundTint(CardInk.card)
                .activitySystemActionForegroundColor(CardInk.ink)
                .widgetURL(FocusLiveActivity.link(context.state))
        } dynamicIsland: { context in
            // The island is only seen on an unlocked phone, so it names everything.
            let card = context.state
            let isOver = FocusLiveActivity.isOver(context)
            let main = CardInk.colour(card.light, .main), bright = CardInk.colour(card.light, .light)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        CardTile(symbol: card.symbol, light: card.light, size: 32)
                        CardHeading(card: card, isOver: isOver, isShort: true)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CardNumber(card: card, isOver: isOver, size: 28)
                        .frame(maxWidth: 110, minHeight: 32, alignment: .trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    CardBody(card: card, isOver: isOver, barColour: main)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: card.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(bright)
                    .accessibilityLabel(card.title)
            } compactTrailing: {
                if card.kind == .due {
                    Text("Start").font(.system(size: 14, weight: .semibold)).foregroundStyle(bright)
                } else if isOver && card.kind != .steps {
                    Image(systemName: "bell.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(bright)
                        .accessibilityLabel("Time is up")
                } else {
                    CardNumber(card: card, isOver: isOver, size: 14, colour: bright)
                        // A clock that counts by itself takes all the width it is given.
                        .frame(maxWidth: card.kind == .steps || card.kind == .paused ? nil : FocusLiveActivity.width(card))
                }
            } minimal: {
                if card.kind == .steps {
                    Text("\(card.step)").font(.system(size: 14, weight: .semibold)).foregroundStyle(bright)
                } else if card.kind == .paused {
                    Image(systemName: "pause.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(bright)
                        .accessibilityLabel("Paused")
                } else if card.kind == .due || isOver {
                    Image(systemName: card.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(bright)
                } else {
                    ProgressView(timerInterval: min(card.startedAt, card.endsAt)...card.endsAt, countsDown: true) { EmptyView() }
                        currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular)
                        .tint(main)
                }
            }
            .keylineTint(main)
            .widgetURL(FocusLiveActivity.link(card))
        }
    }

    /// iOS draws the card again at its end (staleDate); drawn late for another reason, the clock says so.
    private static func isOver(_ context: ActivityViewContext<FocusActivityAttributes>) -> Bool {
        context.state.kind != .paused && (context.isStale || Date() >= context.state.endsAt)
    }

    private static func link(_ card: CardState) -> URL {
        card.kind == .rest ? CardLink.log.url : CardLink.timer.url
    }

    /// Room for "9:59", "59:59" or "1:59:59".
    private static func width(_ card: CardState) -> CGFloat {
        let left = card.endsAt.timeIntervalSince(card.startedAt)
        return left >= 3600 ? 56 : (left >= 600 ? 42 : 34)
    }
}
