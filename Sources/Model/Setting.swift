import Foundation
import SwiftData

/// A row of the server's `settings` table. The value is kept as text.
@Model
final class Setting {
    @Attribute(.unique) var key: String
    var value: String
    var changedAt: String?

    init(key: String, value: String, changedAt: String? = nil) {
        self.key = key
        self.value = value
        self.changedAt = changedAt
    }
}
