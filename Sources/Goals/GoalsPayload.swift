import SwiftUI

/// GET /app/v1/goals (server src/goals/model.js): minutes per goal today and this week against the
/// targets in his Goals note. Minutes come from block timers, then done blocks' planned length,
/// then gym sessions; the server never invents time. Lists are optional on the wire.
struct GoalsPayload: Codable, Equatable {
    struct Goal: Codable, Equatable {
        var name: String
        var targetMinutes: Int
        var doneMinutes: Int
        /// Of doneMinutes: from timers and gym sessions.
        var timedMinutes: Int
        /// Of doneMinutes: blocks marked done with no timer, at their planned length.
        var plannedMinutes: Int
        /// A timer or gym session for this goal is running now.
        var running: Bool

        init(name: String, targetMinutes: Int, doneMinutes: Int, timedMinutes: Int = 0,
             plannedMinutes: Int = 0, running: Bool = false) {
            self.name = name
            self.targetMinutes = targetMinutes
            self.doneMinutes = doneMinutes
            self.timedMinutes = timedMinutes
            self.plannedMinutes = plannedMinutes
            self.running = running
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            targetMinutes = try c.decode(Int.self, forKey: .targetMinutes)
            doneMinutes = (try? c.decodeIfPresent(Int.self, forKey: .doneMinutes)) ?? 0
            timedMinutes = (try? c.decodeIfPresent(Int.self, forKey: .timedMinutes)) ?? 0
            plannedMinutes = (try? c.decodeIfPresent(Int.self, forKey: .plannedMinutes)) ?? 0
            running = (try? c.decodeIfPresent(Bool.self, forKey: .running)) ?? false
        }

        /// Done over target (can pass 1).
        var fraction: Double { targetMinutes > 0 ? Double(doneMinutes) / Double(targetMinutes) : 0 }
        var percent: Int { Int((fraction * 100).rounded()) }
        var isHit: Bool { targetMinutes > 0 && doneMinutes >= targetMinutes }
    }

    struct Today: Codable, Equatable {
        var day: String
        var goals: [Goal]

        init(day: String, goals: [Goal]) {
            self.day = day
            self.goals = goals
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            day = try c.decode(String.self, forKey: .day)
            goals = (try? c.decodeIfPresent([Goal].self, forKey: .goals)) ?? []
        }
    }

    struct Week: Codable, Equatable {
        var start: String
        var end: String
        var goals: [Goal]

        init(start: String, end: String, goals: [Goal]) {
            self.start = start
            self.end = end
            self.goals = goals
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            start = try c.decode(String.self, forKey: .start)
            end = try c.decode(String.self, forKey: .end)
            goals = (try? c.decodeIfPresent([Goal].self, forKey: .goals)) ?? []
        }
    }

    var note: String?
    var noteFound: Bool
    /// Lines in the note's Daily or Weekly section the server could not read.
    var unread: [String]
    var today: Today
    var week: Week

    init(note: String? = nil, noteFound: Bool = true, unread: [String] = [], today: Today, week: Week) {
        self.note = note
        self.noteFound = noteFound
        self.unread = unread
        self.today = today
        self.week = week
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        note = try? c.decodeIfPresent(String.self, forKey: .note)
        noteFound = (try? c.decodeIfPresent(Bool.self, forKey: .noteFound)) ?? true
        unread = (try? c.decodeIfPresent([String].self, forKey: .unread)) ?? []
        today = try c.decode(Today.self, forKey: .today)
        week = try c.decode(Week.self, forKey: .week)
    }

    static func decode(_ data: Data) throws -> GoalsPayload {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(GoalsPayload.self, from: data)
    }
}

/// The goal colours follow the design system's first rule, colour means area (99 - Meta/Design/
/// design.md): study and a module code are Education raspberry, Gym, Health and Free Time are the
/// Free time azure, Routines and Life the Interests teal, Faith purple; anything else is the muted
/// ink. His call on 6 Dec: no amber or green. A module (MECH0026) is drawn as part of Study: a ring
/// dot, indented.
enum GoalsPalette {
    enum Kind: Equatable { case education, free, interests, faith, neutral }

    static func kind(for name: String) -> Kind {
        let key = name.lowercased()
        if key == "study" || isModule(name) { return .education }
        if ["gym", "health", "free time", "free"].contains(key) { return .free } // not a label
        if ["routines", "life"].contains(key) { return .interests }
        if key == "faith" { return .faith }
        return .neutral
    }

    /// A module code such as MECH0026 or COMP0035.
    static func isModule(_ name: String) -> Bool {
        name.range(of: #"^[A-Za-z]{4}\d{4}$"#, options: .regularExpression) != nil
    }

    static func hex(for name: String) -> String? {
        switch kind(for: name) {
        case .education: return Tokens.Hex.education
        case .free: return Tokens.Hex.free
        case .interests: return Tokens.Hex.interests
        case .faith: return Tokens.Hex.faith
        case .neutral: return nil
        }
    }

    static func color(for name: String, palette: Tokens.Palette) -> Color {
        hex(for: name).map { Color(hex: $0) } ?? palette.muted
    }
}

enum GoalsFormat {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f
    }

    private static let key = formatter("yyyy-MM-dd")
    private static let longDay = formatter("EEEE d MMM")
    private static let shortDay = formatter("d MMM")

    /// 80 -> "1 h 20 min", as lengths are written everywhere in the app.
    static func done(_ minutes: Int) -> String {
        ReplanPlanner.lengthText(minutes: max(0, minutes))
    }

    /// The day's heading. The figures can be another day's: offline into a new one, or before he is up.
    static func dayTitle(_ day: String, today: String) -> String {
        guard day != today, let date = key.date(from: day) else { return "Goals Today" }
        return "Goals on " + String(longDay.string(from: date).prefix { $0 != " " })
    }

    /// The week's heading. Offline into a new week the figures are still of the one before.
    static func weekTitle(end: String, today: String) -> String {
        guard key.date(from: end) != nil, today > end else { return "Goals This Week" }
        return today <= DayKey.key(end, addingDays: 7) ? "Goals Last Week" : "Goals for an Earlier Week"
    }

    /// A target for VoiceOver: "20 min", "1 hour", "6 hours", "3 h 45 min".
    static func target(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" } // spoken
        if minutes % 60 == 0 { return minutes == 60 ? "1 hour" : "\(minutes / 60) hours" } // spoken
        return "\(minutes / 60) h \(minutes % 60) min" // spoken
    }

    /// "65% of 20 min".
    static func progress(_ goal: GoalsPayload.Goal) -> String {
        "\(goal.percent)% of \(ReplanPlanner.lengthText(minutes: goal.targetMinutes))"
    }

    /// "2026-12-06" -> "Sunday 6 Dec".
    static func day(_ key: String) -> String {
        guard let date = self.key.date(from: key) else { return key }
        return longDay.string(from: date)
    }

    /// "30 Nov to 6 Dec".
    static func range(_ start: String, _ end: String) -> String {
        guard let a = key.date(from: start), let b = key.date(from: end) else { return "\(start) to \(end)" }
        return "\(shortDay.string(from: a)) to \(shortDay.string(from: b))"
    }

    /// VoiceOver: "Study, 1 hour 20 minutes of 4 hours, 33 percent".
    // labels off: read aloud
    static func spoken(_ goal: GoalsPayload.Goal) -> String {
        let h = goal.doneMinutes / 60
        let m = goal.doneMinutes % 60
        var done: [String] = []
        if h > 0 { done.append(h == 1 ? "1 hour" : "\(h) hours") }
        if m > 0 || h == 0 { done.append(m == 1 ? "1 minute" : "\(m) minutes") }
        var line = "\(goal.name), \(done.joined(separator: " ")) of \(target(goal.targetMinutes)), \(goal.percent) percent"
        if goal.isHit { line += ", target hit" }
        if goal.running { line += ", timing now" }
        return line
    }
    // labels on
}
