import AppIntents
import SwiftUI
import WidgetKit

/// A plus among the widgets under the Lock Screen's clock: it opens the add box.
struct QuickAddWidget: Widget {
    private struct Moment: TimelineEntry { let date: Date }

    private struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Moment { Moment(date: Date()) }
        func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) { completion(Moment(date: Date())) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
            completion(Timeline(entries: [Moment(date: Date())], policy: .never))
        }
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuickAdd", provider: Provider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "plus").font(.system(size: 28, weight: .semibold)).widgetAccentable()
            }
            .accessibilityLabel("Add to Invictus")
            .containerBackground(.clear, for: .widget)
            .widgetURL(CardLink.add.url)
        }
        .configurationDisplayName("Quick Add")
        .description("Opens the add box, ready to type.")
        .supportedFamilies([.accessoryCircular])
    }
}

/// The same for the corner of the Lock Screen, Control Centre and the Action button.
struct QuickAddControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "io.github.akashrstn.invictus.quickadd") {
            ControlWidgetButton(action: QuickAddIntent()) {
                Label("Quick Add", systemImage: "plus")
            }
        }
        .displayName("Quick Add")
        .description("Opens the add box, ready to type.")
    }
}
