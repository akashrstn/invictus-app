import WidgetKit
import SwiftUI

/// The widget extension: the focus timer's Live Activity (lock screen and Dynamic Island).
@main
struct InvictusWidgetBundle: WidgetBundle {
    var body: some Widget {
        FocusLiveActivity()
    }
}
