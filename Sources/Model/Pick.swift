import Foundation
import SwiftData

/// A row of the server's `inbox_picks` table. Only `id` is relied on; the rest is kept when sent.
@Model
final class Pick {
    @Attribute(.unique) var id: String
    var day: String?
    var title: String?
    var area: String?
    var state: String?
    var changedAt: String?

    init(id: String, day: String? = nil, title: String? = nil, area: String? = nil,
         state: String? = nil, changedAt: String? = nil) {
        self.id = id
        self.day = day
        self.title = title
        self.area = area
        self.state = state
        self.changedAt = changedAt
    }
}
