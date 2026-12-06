import Foundation
import SwiftData

/// The area a block is drawn in. The colours live in the design tokens; this is only the mapping.
enum BlockArea: String, CaseIterable {
    case education, faith, interests, free, neutral
}

/// A row of the server's `blocks` table, cached as it arrives. Times stay as the server's text.
@Model
final class Block {
    @Attribute(.unique) var id: String
    var planId: String
    var day: String
    var startAt: String
    var endAt: String
    var title: String
    /// fixed | study | health | life | free
    var kind: String
    var chunkId: String?
    /// recipe | split | routine | none
    var linkType: String
    var link: String?
    /// planned | started | done | not_needed
    var state: String
    var firstStep: String?
    var changedAt: String?

    init(id: String, planId: String = "", day: String, startAt: String, endAt: String, title: String,
         kind: String, chunkId: String? = nil, linkType: String = "none", link: String? = nil,
         state: String = "planned", firstStep: String? = nil, changedAt: String? = nil) {
        self.id = id
        self.planId = planId
        self.day = day
        self.startAt = startAt
        self.endAt = endAt
        self.title = title
        self.kind = kind
        self.chunkId = chunkId
        self.linkType = linkType
        self.link = link
        self.state = state
        self.firstStep = firstStep
        self.changedAt = changedAt
    }
}

extension Block {
    static let statePlanned = "planned"
    static let stateStarted = "started"
    static let stateDone = "done"
    static let stateNotNeeded = "not_needed"

    var start: Date? { ISOTime.parse(startAt) }
    var end: Date? { ISOTime.parse(endAt) }

    /// Length in whole minutes; 0 when a time cannot be read.
    var minutes: Int {
        guard let from = start, let to = end else { return 0 }
        return max(0, Int((to.timeIntervalSince(from) / 60).rounded()))
    }

    var isFinished: Bool { state == Block.stateDone || state == Block.stateNotNeeded }

    /// Kind to area, as decided for N3. A meal (a block linked to a recipe) keeps its kind's
    /// colour like any other block: grey read to Akash as "the colour is gone" (6 Dec 2026).
    var area: BlockArea { Block.areaFor(kind: kind, linkType: linkType) }

    static func areaFor(kind: String, linkType: String?) -> BlockArea {
        switch kind {
        case "study": return .education
        case "life": return .interests
        case "health", "free": return .free
        default: return .neutral
        }
    }
}
