import Foundation
import SwiftData

/// A row of the server's `inbox_picks` table: one pick on the night screen for `day`.
/// `type` is chunk, meal, gym or wish; a wish carries `text`, the others name what was picked in
/// `ref`. A pick taken off has `removedAt`. A placed chunk carries its slot ("HH:MM", minutes).
@Model
final class Pick {
    @Attribute(.unique) var id: String
    var day: String?
    var title: String?
    var area: String?
    var state: String?
    var changedAt: String?
    // Night 4 (all optional, so the store migrates by itself).
    var type: String?
    var ref: String?
    var text: String?
    var removedAt: String?
    var slotStart: String?
    var slotMin: Int?

    init(id: String, day: String? = nil, title: String? = nil, area: String? = nil,
         state: String? = nil, changedAt: String? = nil, type: String? = nil, ref: String? = nil,
         text: String? = nil, removedAt: String? = nil, slotStart: String? = nil, slotMin: Int? = nil) {
        self.id = id
        self.day = day
        self.title = title
        self.area = area
        self.state = state
        self.changedAt = changedAt
        self.type = type
        self.ref = ref
        self.text = text
        self.removedAt = removedAt
        self.slotStart = slotStart
        self.slotMin = slotMin
    }
}

extension Pick {
    static let typeChunk = "chunk"
    static let typeMeal = "meal"
    static let typeGym = "gym"
    static let typeWish = "wish"

    /// Still on the night screen: not taken off.
    var isActive: Bool { removedAt == nil || removedAt?.isEmpty == true }
}
