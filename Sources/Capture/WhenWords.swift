import Foundation

/// A day, a time and a length he typed with a task: "call mum tomorrow 14:30 20 min".
///
/// Kept strict on purpose, so it is easy to predict. The words are read only at the end of the
/// text, or a day or time at the very start ("tomorrow call mum"). A time needs a colon or am/pm,
/// so "chapter 5" and "at 5" are never times. When the words do not add up (two times, "by 5pm",
/// a day left over in the title) nothing is read and the text stays as he typed it.
struct WhenWords: Equatable {
    /// The text without the words that were read.
    var title: String
    /// Days after the open day; nil when he named none.
    var dayOffset: Int?
    /// "tonight" or "this evening".
    var evening = false
    var hour: Int?
    var minute = 0
    var minutes: Int?

    var hasWhen: Bool { dayOffset != nil || hour != nil }

    /// The same words in another place, or with another title, change nothing.
    func sameWhen(as other: WhenWords?) -> Bool {
        guard let other else { return false }
        return dayOffset == other.dayOffset && evening == other.evening && hour == other.hour
            && minute == other.minute && minutes == other.minutes
    }

    /// The server takes up to 4 hours; under 5 minutes is a recipe, not a plan.
    static let lengths = 5...240

    /// Nil when there is nothing to read. `today` is the open day, for "friday".
    static func read(_ text: String, today: String) -> WhenWords? {
        let typed = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let words = typed.map(plain)
        var found = Found()
        var end = words.count
        while let (piece, count) = last(words[..<end], today: today) {
            guard found.add(piece) else { return nil }
            end -= count
        }
        var start = 0
        while let (piece, count) = first(words[start..<end]) {
            guard found.add(piece) else { return nil }
            start += count
        }
        guard found.any, start < end, !blockers.contains(words[end - 1]),
              !shortDays.contains(words[end - 1]) else { return nil }
        // A day or a time still in the title: two answers, so none.
        for index in start..<end {
            if namesDay(words[index]) || time(words[index]) != nil { return nil }
            if namesDate(words[start..<end], at: index) { return nil }
            // "05/01 14:30". With a day named as well, "1/2 pint tomorrow" is a half.
            if found.time != nil, found.offset == nil, isSlashDate(words[index]) { return nil }
            if index + 1 < end, let pair = together([words[index], words[index + 1]]), time(pair) != nil { return nil }
        }
        let title = tidy(typed[start..<end])
        guard title.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return found.words(title: title)
    }

    // MARK: - Pieces

    private enum Piece {
        case day(offset: Int, evening: Bool)
        /// `half` is "am" or "pm" when he said which.
        case time(hour: Int, minute: Int, half: String?)
        case length(Int, hours: Bool)
    }

    private struct Found {
        var offset: Int?
        var evening = false
        var time: (hour: Int, minute: Int, half: String?)?
        var minutes: Int?
        var lastWasMinutes = false

        var any: Bool { offset != nil || time != nil || minutes != nil }

        /// False when the piece says again, or against, what is already known.
        mutating func add(_ piece: Piece) -> Bool {
            defer { if case .length(_, hours: false) = piece { lastWasMinutes = true } else { lastWasMinutes = false } }
            switch piece {
            case let .day(days, isEvening):
                guard offset == nil else { return false }
                offset = days
                evening = isEvening
            case let .time(hour, minute, half):
                guard time == nil else { return false }
                time = (hour, minute, half)
            case let .length(length, hours):
                // "1 hour 30 min", read from the end.
                if let have = minutes {
                    guard hours, lastWasMinutes else { return false }
                    minutes = have + length
                } else {
                    minutes = length
                }
            }
            return true
        }

        func words(title: String) -> WhenWords? {
            if let minutes, !WhenWords.lengths.contains(minutes) { return nil }
            var hour = time?.hour
            if evening, let said = hour {
                // "tonight 7:30" is half past seven in the evening.
                if time?.half == nil, (4..<12).contains(said) { hour = said + 12 }
                if let now = hour, (4..<16).contains(now) { return nil }
            }
            return WhenWords(title: title, dayOffset: offset, evening: evening, hour: hour,
                             minute: time?.minute ?? 0, minutes: minutes)
        }
    }

    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let shortDays: Set<String> = ["mon", "tue", "tues", "wed", "thu", "thur", "thurs", "fri", "sat", "sun"]
    /// After one of these the time is a deadline, a range, a repeat or part of a name, not when to do it.
    private static let blockers: Set<String> = [
        "by", "before", "until", "till", "til", "after", "since", "from", "to", "in", "at", "for", "due", "every", "each",
        "next", "last", "the", "of", "and", "or", "vs", "black", "good",
    ]

    private static func namesDay(_ word: String) -> Bool {
        ["today", "tonight", "tomorrow"].contains(word) || weekdays.contains(word)
    }

    private static let months: Set<String> = [
        "jan", "january", "feb", "february", "mar", "march", "apr", "april", "may", "jun", "june", "jul", "july",
        "aug", "august", "sep", "sept", "september", "oct", "october", "nov", "november", "dec", "december",
    ]

    /// A month with a day of it beside it: "5 jan", "jan 5th", "5th of january" or "5jan".
    private static func namesDate(_ words: ArraySlice<String>, at index: Int) -> Bool {
        let word = words[index]
        let number = word.prefix(while: \.isNumber)
        if !number.isEmpty, isDayNumber(String(number)), months.contains(String(word.dropFirst(number.count))) { return true }
        guard months.contains(word) else { return false }
        if index + 1 < words.endIndex, isDayNumber(words[index + 1]) { return true }
        var before = index - 1
        if before >= words.startIndex, words[before] == "of" { before -= 1 }
        return before >= words.startIndex && isDayNumber(words[before])
    }

    /// "5", "05" or "5th".
    private static func isDayNumber(_ word: String) -> Bool {
        guard let match = word.wholeMatch(of: #/(\d{1,2})(?:st|nd|rd|th)?/#), let day = Int(match.1) else { return false }
        return (1...31).contains(day)
    }

    /// "05/01" or "5/1/27", day first.
    private static func isSlashDate(_ word: String) -> Bool {
        guard let match = word.wholeMatch(of: #/(\d{1,2})\/(\d{1,2})(?:\/\d{2,4})?/#),
              let day = Int(match.1), let month = Int(match.2) else { return false }
        return (1...31).contains(day) && (1...12).contains(month)
    }

    /// The longest piece at the end of the words, with its "at", "on", "this" or "for".
    private static func last(_ words: ArraySlice<String>, today: String) -> (Piece, Int)? {
        for count in [2, 1] where words.count >= count {
            let tail = Array(words.suffix(count))
            guard let piece = piece(tail, today: today) else { continue }
            let before = words.dropLast(count).last
            let joins: Bool
            switch piece {
            case .time: joins = before == "at"
            case .length: joins = before == "for"
            case .day: joins = weekdays.contains(tail[0]) && (before == "on" || before == "this")
            }
            return (piece, count + (joins ? 1 : 0))
        }
        return nil
    }

    /// At the start only today, tonight, tomorrow or a time: "friday prayer" and "2 min noodles" are names.
    private static func first(_ words: ArraySlice<String>) -> (Piece, Int)? {
        for count in [2, 1] where words.count >= count {
            guard let piece = piece(Array(words.prefix(count)), today: nil) else { continue }
            if case .length = piece { continue }
            return (piece, count)
        }
        return nil
    }

    /// `today` nil leaves weekdays unread.
    private static func piece(_ words: [String], today: String?) -> Piece? {
        if let one = together(words) {
            if let time = time(one) { return time }
            if let length = length(one) { return length }
        }
        switch words {
        case ["today"]: return .day(offset: 0, evening: false)
        case ["tonight"], ["this", "evening"]: return .day(offset: 0, evening: true)
        case ["tomorrow"], ["tomorrow", "morning"]: return .day(offset: 1, evening: false)
        case ["tomorrow", "evening"], ["tomorrow", "night"]: return .day(offset: 1, evening: true)
        default: break
        }
        // The next one, so "friday" on a Friday is a week away.
        if let today, words.count == 1, let index = weekdays.firstIndex(of: words[0]),
           let noon = DayKey.date(day: today, hour: 12, minute: 0) {
            let now = DayKey.calendar.component(.weekday, from: noon) - 1
            return .day(offset: (index - now + 6) % 7 + 1, evening: false)
        }
        return nil
    }

    /// "20 min" reads as "20min", but "chapter 2 20min" is not 220 minutes.
    private static func together(_ words: [String]) -> String? {
        guard words.count > 1 else { return words.first }
        return words.last?.allSatisfy(\.isLetter) == true ? words.joined() : nil
    }

    /// "5pm", "5:30pm", "5.30pm" or "14:30".
    private static func time(_ word: String) -> Piece? {
        if let match = word.wholeMatch(of: #/(\d{1,2})(?:[:.](\d{2}))?(am|pm)/#),
           let hour = Int(match.1), (1...12).contains(hour) {
            let minute = match.2.flatMap { Int($0) } ?? 0
            guard minute < 60 else { return nil }
            return .time(hour: hour % 12 + (match.3 == "pm" ? 12 : 0), minute: minute, half: String(match.3))
        }
        if let match = word.wholeMatch(of: #/(\d{1,2}):(\d{2})/#),
           let hour = Int(match.1), let minute = Int(match.2), hour < 24, minute < 60 {
            return .time(hour: hour, minute: minute, half: nil)
        }
        return nil
    }

    /// "20min", "20 minutes", "2h", "1.5 hours" or "1h30".
    private static func length(_ word: String) -> Piece? {
        if let match = word.wholeMatch(of: #/(\d{1,3})(?:min|mins|minute|minutes)/#), let minutes = Int(match.1) {
            return .length(minutes, hours: false)
        }
        if let match = word.wholeMatch(of: #/(\d)h(\d{2})/#), let hours = Int(match.1), let minutes = Int(match.2), minutes < 60 {
            return .length(hours * 60 + minutes, hours: false)
        }
        if let match = word.wholeMatch(of: #/(\d(?:\.5)?)(?:h|hr|hrs|hour|hours)/#), let hours = Double(match.1) {
            return .length(Int(hours * 60), hours: true)
        }
        return nil
    }

    // MARK: - Text

    private static func plain(_ word: String) -> String {
        var word = word.lowercased()
        while let end = word.last, ",.;:!?".contains(end) { word.removeLast() }
        return word
    }

    /// The words left, without the comma or dash that led to the time.
    private static func tidy(_ words: ArraySlice<String>) -> String {
        let marks = CharacterSet(charactersIn: ",;:-\u{2013}\u{2014} ")
        return words.joined(separator: " ").trimmingCharacters(in: marks)
    }
}
