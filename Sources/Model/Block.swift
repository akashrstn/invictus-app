import Foundation
import SwiftData

/// The area a block is drawn in. The colours live in the design tokens; this is only the mapping.
enum BlockArea: String, CaseIterable {
    case education, faith, interests, free, adventures, applications, neutral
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
    /// The board of its card ("adventures"); nil without a card, or from an older server.
    var board: String?
    /// The module or part of that board it sits in ("MECH0026 Fluids"); nil without one, or from an older server.
    var lane: String?

    init(id: String, planId: String = "", day: String, startAt: String, endAt: String, title: String,
         kind: String, chunkId: String? = nil, linkType: String = "none", link: String? = nil,
         state: String = "planned", firstStep: String? = nil, changedAt: String? = nil,
         board: String? = nil, lane: String? = nil) {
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
        self.board = board
        self.lane = lane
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

    /// Which module or part of a board it is from, in the few letters a row has room for: the module's
    /// code when its name has one, else the name (Akash, 28 Dec 2026: "CW1" alone does not say whose).
    var place: String? {
        guard let lane, !lane.isEmpty else { return nil }
        return lane.range(of: #"\b[A-Z]{4}\d{4}\b"#, options: .regularExpression).map { String(lane[$0]) } ?? lane
    }

    /// The title over a line that already says Routine: the word is not said twice (Akash, 28 Dec 2026).
    var titleWithoutKind: String {
        let end = " routine" // not a label
        guard linkType == "routine", title.lowercased().hasSuffix(end) else { return title }
        let rest = title.dropLast(end.count).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? title : rest
    }

    /// Kind to area, as decided for N3. A meal (a block linked to a recipe) keeps its kind's
    /// colour like any other block: grey read to Akash as "the colour is gone" (6 Dec 2026).
    var area: BlockArea { Block.areaFor(kind: kind, linkType: linkType, board: board) }

    /// A card's block has its board's colour, as on the laptop (Akash, 23 Dec 2026); the rest go by kind.
    static func areaFor(kind: String, linkType: String?, board: String? = nil) -> BlockArea {
        switch board {
        case "education": return .education
        case "interests": return .interests
        case "adventures": return .adventures
        case "applications": return .applications
        default: break
        }
        switch kind {
        case "study": return .education
        case "life": return .interests
        case "health", "free": return .free
        default: return .neutral
        }
    }
}
