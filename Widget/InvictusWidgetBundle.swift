import WidgetKit
import SwiftUI

/// The widget extension: Now and Next on the Home Screen, the small ones on the Lock Screen, the add
/// control, and the card on the Lock Screen and in the Dynamic Island.
@main
struct InvictusWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowWidget()
        StretchWidget()
        FreeAtWidget()
        NextUpWidget()
        BloomWidget()
        PlanWidgets().body
        GlanceWidget()
        QuickAddWidget()
        QuickAddControl()
        FocusLiveActivity()
    }
}
