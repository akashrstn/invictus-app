import Foundation

/// The `gym` object the server sends on every sync (N10): the splits read from his notes, each
/// exercise with its working weight, last three sessions, trend and suggested next target, which
/// split is today's or tomorrow's, and the session being logged. The phone caches it whole, so
/// the Gym tab works with no signal.
///
/// Every part decodes leniently: an unreadable item is skipped, never the whole object.
struct GymPayload: Codable, Equatable {
    var splits: [GymSplit]
    /// By exercise name (the note's name; it is the same exercise on every split: D67).
    var exercises: [String: GymExercise]
    var todaySplit: String?
    var tomorrowSplit: String?
    /// The split after the last one he trained (nil: none yet, or an older server).
    var nextSplit: String? = nil
    /// His last sessions, newest first.
    var past: [GymPastSession] = []
    var session: GymServerSession?

    static let empty = GymPayload(splits: [], exercises: [:], todaySplit: nil, tomorrowSplit: nil, session: nil)

    init(splits: [GymSplit], exercises: [String: GymExercise], todaySplit: String?, tomorrowSplit: String?,
         session: GymServerSession?) {
        self.splits = splits
        self.exercises = exercises
        self.todaySplit = todaySplit
        self.tomorrowSplit = tomorrowSplit
        self.session = session
    }

    enum CodingKeys: String, CodingKey { case splits, exercises, todaySplit, tomorrowSplit, nextSplit, past, session }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        splits = GymPayload.list(c, .splits)
        // Re-keyed by each exercise's own name, so a key decoding strategy cannot change a name.
        var byName: [String: GymExercise] = [:]
        if let raw = try? c.decodeIfPresent([String: GymLenient<GymExercise>].self, forKey: .exercises) {
            for (key, item) in raw {
                guard let exercise = item.value else { continue }
                byName[exercise.name.isEmpty ? key : exercise.name] = exercise
            }
        }
        exercises = byName
        todaySplit = try? c.decodeIfPresent(String.self, forKey: .todaySplit)
        tomorrowSplit = try? c.decodeIfPresent(String.self, forKey: .tomorrowSplit)
        nextSplit = try? c.decodeIfPresent(String.self, forKey: .nextSplit)
        past = GymPayload.list(c, .past)
        session = try? c.decodeIfPresent(GymServerSession.self, forKey: .session)
    }

    static func list<T: Decodable, K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [T] {
        guard let items = try? c.decodeIfPresent([GymLenient<T>].self, forKey: key) else { return [] }
        return items.compactMap { $0.value }
    }

    var hasSplits: Bool { !splits.isEmpty }

    func split(named name: String?) -> GymSplit? {
        guard let name else { return nil }
        return splits.first { $0.name == name }
    }

    // MARK: Cache

    func cacheData() -> Data? { try? JSONEncoder().encode(self) }

    static func fromCache(_ data: Data?) -> GymPayload {
        guard let data, let payload = try? JSONDecoder().decode(GymPayload.self, from: data) else { return .empty }
        return payload
    }
}

/// Decodes one item, or nil when it cannot be read.
struct GymLenient<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// A split note: muscle groups, each with its slots.
struct GymSplit: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var groups: [GymGroup]
    /// The last day he trained it.
    var lastDay: String? = nil

    init(id: String, name: String, groups: [GymGroup]) {
        self.id = id
        self.name = name
        self.groups = groups
    }

    enum CodingKeys: String, CodingKey { case id, name, groups, lastDay }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? name
        groups = GymPayload.list(c, .groups)
        lastDay = try? c.decodeIfPresent(String.self, forKey: .lastDay)
    }

    var slots: [GymSlot] { groups.flatMap { $0.slots } }
}

/// How a block of the day is done, read by the server from its heading in his note.
struct GymBlock: Codable, Equatable {
    enum Kind: String, Codable {
        /// Straight sets, with a rest after each.
        case alone
        /// A set of each with no rest between, then the rest.
        case pair
        /// A set of each, with a rest after every set.
        case alternate
    }

    /// "Pair at the bench"
    var title: String
    var kind: Kind
    /// Two machines he does as a pair when both are free.
    var canPair: Bool
    /// Seconds; nil when the note gives none.
    var rest: Int?
    /// Half reps, in the stretched half.
    var half: Bool

    init(title: String, kind: Kind = .alone, canPair: Bool = false, rest: Int? = nil, half: Bool = false) {
        self.title = title
        self.kind = kind
        self.canPair = canPair
        self.rest = rest
        self.half = half
    }

    enum CodingKeys: String, CodingKey { case title, kind, canPair, rest, half }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        kind = (try? c.decodeIfPresent(Kind.self, forKey: .kind)) ?? .alone
        canPair = (try? c.decodeIfPresent(Bool.self, forKey: .canPair)) ?? false
        let seconds = try? c.decodeIfPresent(Int.self, forKey: .rest)
        rest = seconds.flatMap { $0 > 0 ? $0 : nil }
        half = (try? c.decodeIfPresent(Bool.self, forKey: .half)) ?? false
    }
}

struct GymGroup: Codable, Equatable, Identifiable {
    var name: String
    var slots: [GymSlot]
    /// Nil when the heading is only a muscle, or from an older server.
    var block: GymBlock? = nil
    var id: String { name }

    init(name: String, slots: [GymSlot]) {
        self.name = name
        self.slots = slots
    }

    enum CodingKeys: String, CodingKey { case name, slots, block }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        slots = GymPayload.list(c, .slots)
        block = try? c.decodeIfPresent(GymBlock.self, forKey: .block)
    }
}

/// One line of a split: one exercise, or a pick-one group ("A or B"), with this split's
/// sets × reps. A gap in his note ("?") has no sets or reps (`given` false).
struct GymSlot: Codable, Equatable, Identifiable {
    var key: String
    var options: [String]
    var sets: Int?
    var repsLow: Int?
    var repsHigh: Int?
    var given: Bool
    /// His note asks for a warm-up set before this one. Nil: the note does not say.
    var warmup: Bool? = nil
    /// What to set up: "Pulley at 6".
    var cues: [String] = []
    var id: String { key }

    init(key: String, options: [String], sets: Int?, repsLow: Int?, repsHigh: Int?, given: Bool = true) {
        self.key = key
        self.options = options
        self.sets = sets
        self.repsLow = repsLow
        self.repsHigh = repsHigh
        self.given = given
    }

    enum CodingKeys: String, CodingKey { case key, options, sets, repsLow, repsHigh, given, warmup, cues }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        options = (try? c.decodeIfPresent([String].self, forKey: .options)) ?? []
        key = (try? c.decodeIfPresent(String.self, forKey: .key)) ?? options.joined(separator: " or ")
        sets = try? c.decodeIfPresent(Int.self, forKey: .sets)
        repsLow = try? c.decodeIfPresent(Int.self, forKey: .repsLow)
        repsHigh = try? c.decodeIfPresent(Int.self, forKey: .repsHigh)
        given = (try? c.decodeIfPresent(Bool.self, forKey: .given)) ?? (sets != nil)
        warmup = try? c.decodeIfPresent(Bool.self, forKey: .warmup)
        cues = (try? c.decodeIfPresent([String].self, forKey: .cues)) ?? []
        if options.isEmpty { throw DecodingError.dataCorruptedError(forKey: .options, in: c, debugDescription: "no options") }
    }

    var isPickOne: Bool { options.count > 1 }
    /// Sets to show: the split's number, or 3 for a gap (a placeholder until he fills it in).
    var plannedSets: Int { max(1, sets ?? 3) }

    /// "6 to 8 Reps", "5 Reps", or nil for a gap.
    var range: String? {
        guard let high = repsHigh else { return nil }
        guard let low = repsLow, low < high else { return GymFormat.reps(high) }
        return "\(low) to \(high) Reps"
    }

    /// "3 × 8", "3 × 6-8", or "Sets not set yet" for a gap.
    var setsReps: String {
        guard let sets, let high = repsHigh else { return "Sets Not Set Yet" }
        guard let low = repsLow, low < high else { return "\(sets) × \(high)" }
        return "\(sets) × \(low)-\(high)"
    }
}

/// One session he has done, for the list at the foot of the Gym tab.
struct GymPastSession: Codable, Equatable, Identifiable {
    struct Exercise: Codable, Equatable {
        var name: String
        var sets: [GymHistorySet]
    }

    var id: String
    var day: String
    var split: String
    /// How long it took; nil when he never finished it.
    var minutes: Int?
    var exercises: [Exercise]

    var setCount: Int { exercises.reduce(0) { $0 + $1.sets.count } }
}

/// One exercise: its note, working weight and history.
struct GymExercise: Codable, Equatable {
    var name: String
    var equipment: String
    var muscle: String
    var unit: String
    var settings: String
    var how: String
    /// What to mind on the plan he follows now.
    var focus: String = ""
    var step: Double
    /// The note does not exist yet (a placeholder).
    var missing: Bool
    /// The working weight; nil is bodyweight or "not given yet".
    var weight: Double?
    var history: [GymHistorySession]
    var best: GymSet?
    var trend: [GymTrendPoint]
    var suggestion: GymSuggestion?
    /// The one warm-up set before the working sets; nil from a server that does not send it.
    var warmup: GymWarmup?

    init(name: String, equipment: String = "", muscle: String = "", unit: String = "kg", settings: String = "",
         how: String = "", step: Double = 2.5, missing: Bool = false, weight: Double? = nil,
         history: [GymHistorySession] = [], best: GymSet? = nil, trend: [GymTrendPoint] = [],
         suggestion: GymSuggestion? = nil, warmup: GymWarmup? = nil) {
        self.name = name
        self.equipment = equipment
        self.muscle = muscle
        self.unit = unit
        self.settings = settings
        self.how = how
        self.step = step
        self.missing = missing
        self.weight = weight
        self.history = history
        self.best = best
        self.trend = trend
        self.suggestion = suggestion
        self.warmup = warmup
    }

    enum CodingKeys: String, CodingKey {
        case name, equipment, muscle, unit, settings, how, focus, step, missing, weight, history, best, trend, suggestion, warmup
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        equipment = (try? c.decodeIfPresent(String.self, forKey: .equipment)) ?? ""
        muscle = (try? c.decodeIfPresent(String.self, forKey: .muscle)) ?? ""
        unit = (try? c.decodeIfPresent(String.self, forKey: .unit)) ?? "kg"
        settings = (try? c.decodeIfPresent(String.self, forKey: .settings)) ?? ""
        how = (try? c.decodeIfPresent(String.self, forKey: .how)) ?? ""
        focus = (try? c.decodeIfPresent(String.self, forKey: .focus)) ?? ""
        let rawStep = (try? c.decodeIfPresent(Double.self, forKey: .step)) ?? 2.5
        step = rawStep > 0 ? rawStep : 2.5
        missing = (try? c.decodeIfPresent(Bool.self, forKey: .missing)) ?? false
        weight = try? c.decodeIfPresent(Double.self, forKey: .weight)
        history = GymPayload.list(c, .history)
        best = try? c.decodeIfPresent(GymSet.self, forKey: .best)
        trend = GymPayload.list(c, .trend)
        suggestion = try? c.decodeIfPresent(GymSuggestion.self, forKey: .suggestion)
        warmup = try? c.decodeIfPresent(GymWarmup.self, forKey: .warmup)
    }

    /// The reps that go with the working weight. While a new weight is only suggested, its reps
    /// belong to that weight, so the split's own reps show.
    func workingReps(in slot: GymSlot) -> Int? {
        if let suggestion, suggestion.asksForDecision { return slot.repsHigh ?? suggestion.reps }
        return suggestion?.reps ?? slot.repsHigh
    }

    /// Done with his own weight, with or without more on a belt.
    var isBodyweight: Bool { equipment.lowercased().hasPrefix("bodyweight") }

    /// Bodyweight that takes added weight: a pull-up with a belt, not a leg raise.
    var takesWeight: Bool { !isBodyweight || equipment.lowercased().contains(" weight") } // not a label

    /// Each arm or side does the set on its own.
    var isOneSided: Bool {
        let words = (how + " " + focus).lowercased()
        return ["per arm", "per side", "each arm", "each side", "switch arms", "switch sides"].contains { words.contains($0) } // not a label
    }

    /// "Chest, dumbbells, bench on notch 3" style detail line.
    var detail: String {
        [muscle, equipment, settings].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// The warm-up set the server works out: about 60% of the working weight for 6 reps, or bodyweight
/// (weight nil) for half the working reps. Both nil means there is nothing to show.
struct GymWarmup: Codable, Equatable {
    var weight: Double?
    var reps: Int?

    init(weight: Double?, reps: Int?) {
        self.weight = weight
        self.reps = reps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weight = try? c.decodeIfPresent(Double.self, forKey: .weight)
        reps = try? c.decodeIfPresent(Int.self, forKey: .reps)
    }
}

/// A set as reps and the weight lifted (weight optional: D23).
struct GymSet: Codable, Equatable {
    var reps: Int
    var weight: Double?

    init(reps: Int, weight: Double?) {
        self.reps = reps
        self.weight = weight
    }
}

/// One past session of an exercise.
struct GymHistorySession: Codable, Equatable {
    var sessionId: String
    var day: String
    var sets: [GymHistorySet]

    init(sessionId: String, day: String, sets: [GymHistorySet]) {
        self.sessionId = sessionId
        self.day = day
        self.sets = sets
    }

    enum CodingKeys: String, CodingKey { case sessionId, day, sets }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = (try? c.decodeIfPresent(String.self, forKey: .sessionId)) ?? ""
        day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? ""
        sets = GymPayload.list(c, .sets)
    }
}

struct GymHistorySet: Codable, Equatable {
    var setNo: Int
    var reps: Int
    var weight: Double?

    init(setNo: Int, reps: Int, weight: Double?) {
        self.setNo = setNo
        self.reps = reps
        self.weight = weight
    }
}

/// The top set of one session, for the chart.
struct GymTrendPoint: Codable, Equatable {
    var day: String
    var top: Double?
    var reps: Int?
    var e1rm: Double?

    init(day: String, top: Double?, reps: Int?, e1rm: Double?) {
        self.day = day
        self.top = top
        self.reps = reps
        self.e1rm = e1rm
    }
}

/// The server's suggested next target (the rule in invictus-server src/gym/progression.js).
struct GymSuggestion: Codable, Equatable {
    var weight: Double?
    var reps: Int?
    /// up | hold | down | none
    var change: String
    var reason: String

    init(weight: Double?, reps: Int?, change: String, reason: String) {
        self.weight = weight
        self.reps = reps
        self.change = change
        self.reason = reason
    }

    enum CodingKeys: String, CodingKey { case weight, reps, change, reason }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weight = try? c.decodeIfPresent(Double.self, forKey: .weight)
        reps = try? c.decodeIfPresent(Int.self, forKey: .reps)
        change = (try? c.decodeIfPresent(String.self, forKey: .change)) ?? "none"
        reason = (try? c.decodeIfPresent(String.self, forKey: .reason)) ?? ""
    }

    /// A change worth a decision: up or down.
    var asksForDecision: Bool { change == "up" || change == "down" }
}

/// The session the server knows about (the running one, or today's last).
struct GymServerSession: Codable, Equatable {
    var id: String
    var split: String
    var day: String
    var startedAt: String
    var endedAt: String?
    var sets: [GymServerSet]
    var choices: [String: String]

    init(id: String, split: String, day: String, startedAt: String, endedAt: String?, sets: [GymServerSet],
         choices: [String: String]) {
        self.id = id
        self.split = split
        self.day = day
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.sets = sets
        self.choices = choices
    }

    enum CodingKeys: String, CodingKey { case id, split, day, startedAt, endedAt, sets, choices }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        split = (try? c.decodeIfPresent(String.self, forKey: .split)) ?? ""
        day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? ""
        startedAt = (try? c.decodeIfPresent(String.self, forKey: .startedAt)) ?? ""
        endedAt = try? c.decodeIfPresent(String.self, forKey: .endedAt)
        sets = GymPayload.list(c, .sets)
        choices = (try? c.decodeIfPresent([String: String].self, forKey: .choices)) ?? [:]
    }
}

struct GymServerSet: Codable, Equatable {
    var id: String
    var exercise: String
    var setNo: Int
    var reps: Int
    var weight: Double?
    var at: String?

    init(id: String, exercise: String, setNo: Int, reps: Int, weight: Double?, at: String?) {
        self.id = id
        self.exercise = exercise
        self.setNo = setNo
        self.reps = reps
        self.weight = weight
        self.at = at
    }
}

/// Weights as he writes them: "75", "62.5", "7.9"; nil is no weight.
enum GymFormat {
    static func number(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }

    /// "28 kg", or nil for no weight.
    static func weight(_ value: Double?, unit: String = "kg") -> String? {
        guard let value else { return nil }
        return "\(number(value)) \(unit)"
    }

    /// "Warm-up: 1 × 6 at 45 kg", "Warm-up: 1 × 4 at bodyweight", or nil when there is none.
    static func warmup(_ warmup: GymWarmup?, unit: String = "kg") -> String? {
        guard let warmup, let reps = warmup.reps else { return nil }
        return "Warm-Up: 1 × \(reps) at \(weight(warmup.weight, unit: unit) ?? "Bodyweight")"
    }
}
