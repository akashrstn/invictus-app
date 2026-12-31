import Foundation

/// One set of the day: which line of the split, and which set of it.
struct GymSpot: Codable, Hashable {
    var slot: String
    var setNo: Int
}

/// The order the sets are done in, and the rest between two of them, from how his note says each
/// block is done: straight sets, or a pair taken in turns. No state of its own.
enum GymPlan {
    /// The two exercises are done in turns.
    static func takesTurns(_ group: GymGroup, paired: Bool) -> Bool {
        guard group.slots.count > 1, let block = group.block else { return false }
        return block.kind != .alone || (block.canPair && paired)
    }

    /// Every planned set of a block in the order it is done. In a pair, an extra set of one comes last.
    static func order(_ group: GymGroup, paired: Bool) -> [GymSpot] {
        guard takesTurns(group, paired: paired) else {
            return group.slots.flatMap { slot in (1...slot.plannedSets).map { GymSpot(slot: slot.key, setNo: $0) } }
        }
        let rounds = group.slots.map(\.plannedSets).max() ?? 1
        return (1...rounds).flatMap { round in
            group.slots.filter { round <= $0.plannedSets }.map { GymSpot(slot: $0.key, setNo: round) }
        }
    }

    /// The set that follows `spot` (nil: the first of the day). He stays in the block he is in until it
    /// is done, wherever in the day he began, then goes on to the next one with a set left.
    static func next(after spot: GymSpot?, in split: GymSplit, paired: (GymGroup) -> Bool,
                     isDone: (GymSpot) -> Bool) -> GymSpot? {
        let groups = split.groups
        func first(in some: [GymGroup]) -> GymSpot? {
            for group in some {
                if let open = order(group, paired: paired(group)).first(where: { !isDone($0) }) { return open }
            }
            return nil
        }
        guard let spot, let at = groups.firstIndex(where: { $0.slots.contains { $0.key == spot.slot } }) else {
            return first(in: groups)
        }
        let here = groups[at]
        // Straight sets: this exercise first, also when he began with the block's second one.
        if !takesTurns(here, paired: paired(here)),
           let same = order(here, paired: false).first(where: { $0.slot == spot.slot && !isDone($0) }) { return same }
        return first(in: [here] + groups[(at + 1)...] + groups[..<at])
    }

    /// Seconds to rest between two sets: 0 to go straight on, nil when his note does not say.
    static func rest(after spot: GymSpot, before next: GymSpot, in split: GymSplit, paired: (GymGroup) -> Bool) -> Int? {
        guard let group = split.groups.first(where: { $0.slots.contains { $0.key == spot.slot } }), let block = group.block else { return nil }
        let sameRound = next.slot != spot.slot && next.setNo == spot.setNo && group.slots.contains { $0.key == next.slot }
        if block.kind != .alternate, takesTurns(group, paired: paired(group)), sameRound { return 0 }
        return block.rest
    }

    // MARK: - What to lift next time

    struct NextTime: Equatable {
        var weight: Double?
        var reps: Int?
        var goesUp: Bool
    }

    /// The server's rule (src/gym/progression.js), so it also works with no signal: every planned set
    /// at the top of the range means one step more, from the bottom of it. Else the same weight.
    static func nextTime(slot: GymSlot, exercise: GymExercise, sets: [LocalGymSet]) -> NextTime? {
        guard !sets.isEmpty else { return nil }
        let top = sets.compactMap(\.weight).max()
        let atTop = sets.filter { top == nil || $0.weight == top }.prefix(slot.plannedSets)
        guard let high = slot.repsHigh, slot.given, atTop.count >= slot.plannedSets, atTop.allSatisfy({ $0.reps >= high }) else {
            return NextTime(weight: top, reps: slot.repsHigh, goesUp: false)
        }
        // From no weight only a belt lift goes up. A machine logged without one has a weight he did not give.
        if top == nil && !(exercise.isBodyweight && exercise.takesWeight) { return NextTime(weight: nil, reps: high, goesUp: false) }
        return NextTime(weight: ((top ?? 0) + exercise.step).rounded(toPlaces: 2), reps: slot.repsLow ?? high, goesUp: true)
    }

    /// More than he has ever done: a heavier top set, or more reps at the heaviest. `earlier` is his
    /// sets of today before this one. Never on the first day of an exercise, when everything is new.
    static func isBest(_ set: GymSet, trend: [GymTrendPoint], today: String, earlier: [LocalGymSet]) -> Bool {
        let past = trend.filter { $0.day != today && $0.reps != nil }
        guard !past.isEmpty, set.reps > 0 else { return false }
        var marks = past.map { (weight: $0.top ?? 0, reps: $0.reps ?? 0) }
        marks += earlier.map { (weight: $0.weight ?? 0, reps: $0.reps) }
        let weight = set.weight ?? 0
        let most = marks.map(\.weight).max() ?? 0
        if weight != most { return weight > most }
        return set.reps > (marks.filter { $0.weight == most }.map(\.reps).max() ?? 0)
    }

    /// About 60% of the weight he is about to lift, on the exercise's step; the server's when there is none.
    static func warmup(for weight: Double?, exercise: GymExercise) -> GymWarmup? {
        guard let weight, weight > 0, !exercise.isBodyweight else { return exercise.warmup.flatMap { $0.reps == nil ? nil : $0 } }
        let step = exercise.step
        return GymWarmup(weight: max(step, (weight * 0.6 / step).rounded() * step).rounded(toPlaces: 2), reps: 6)
    }
}

extension Double {
    /// Rounded to `places` decimals, to keep weights free of float noise (62.5, not 62.49999).
    func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (self * factor).rounded() / factor
    }
}
