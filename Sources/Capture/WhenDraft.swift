import Foundation

/// What the When row of the + sheet holds: the chips, and the words read from the text. The words
/// set the chips; a chip he taps himself wins until he types another day or time.
struct WhenDraft: Equatable {
    static let usualMinutes = 30

    private(set) var when: QuickWhen = .none
    private(set) var minutes = WhenDraft.usualMinutes
    private(set) var picked: Date
    /// What was read from the text, if anything.
    private(set) var words: WhenWords?
    private var whenByHand = false
    /// The length to go back to when a typed one is deleted.
    private var ownMinutes = WhenDraft.usualMinutes
    /// He said the words belong to the title.
    private var asTyped = false
    /// Half a word ("tomorrow 1" on the way to "tomorrow 14:30") reads as nothing. The chips hold
    /// until he pauses (`settle`), so they do not jump at every letter.
    private(set) var isHeld = false
    private var lastText = ""

    init(now: Date) {
        picked = DayMoves.roundedUp(now)
    }

    /// The title that goes on the day. With no time chosen the text is sent just as he typed it.
    func title(for text: String) -> String {
        if when != .none, let words { return words.title }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The words were taken out of the title, so the sheet says what is left.
    var shortensTitle: Bool { when != .none && words != nil }

    mutating func typed(_ text: String, today: String, now: Date, morning: QuickWhen.Morning = QuickWhen.noMorning) {
        if text.allSatisfy(\.isWhitespace) { asTyped = false }
        let grew = text.count > lastText.count && text.hasPrefix(lastText)
        lastText = text
        let read = asTyped ? nil : WhenWords.read(text, today: today)
        if read == nil, words != nil, grew {
            isHeld = true
            return
        }
        take(read, today: today, now: now, morning: morning)
    }

    /// He has stopped typing: what he left does not read as a time.
    mutating func settle(today: String, now: Date) {
        if isHeld { take(nil, today: today, now: now, morning: QuickWhen.noMorning) }
    }

    private mutating func take(_ read: WhenWords?, today: String, now: Date, morning: QuickWhen.Morning) {
        isHeld = false
        let old = words
        words = read
        if words == nil && old == nil { return }
        if let words, words.sameWhen(as: old) { return }
        if let words, words.hasWhen {
            // "Tomorrow" tapped first, then "5pm" typed: tomorrow at 5.
            let offset = words.dayOffset ?? (whenByHand && when == .tomorrow ? 1 : nil)
            apply(words, offset: offset, today: today, now: now, morning: morning)
            whenByHand = false
        } else if old?.hasWhen == true, !whenByHand {
            when = .none
        }
        if let typed = words?.minutes {
            minutes = typed
        } else if old?.minutes != nil {
            minutes = ownMinutes
        }
    }

    private mutating func apply(_ words: WhenWords, offset: Int?, today: String, now: Date, morning: QuickWhen.Morning) {
        if let hour = words.hour ?? (words.evening && offset != 0 ? QuickWhen.eveningHour : nil) {
            var day = DayKey.key(today, addingDays: offset ?? 0)
            guard var at = DayKey.date(day: day, hour: hour, minute: words.minute) else { return }
            // A time with no day that has gone by means the next one.
            if offset == nil, at < now {
                day = DayKey.key(day, addingDays: 1)
                at = DayKey.date(day: day, hour: hour, minute: words.minute) ?? at
            }
            picked = at
            when = .pick
        } else if words.evening {
            when = .later
        } else if offset == 0 {
            when = .next
        } else if offset == 1 {
            when = .tomorrow
        } else if let offset {
            picked = QuickWhen.opening(of: DayKey.key(today, addingDays: offset), now: now, morning: morning)
            when = .pick
        }
    }

    // MARK: - His taps

    mutating func choose(_ next: QuickWhen, today: String, now: Date) {
        // He typed only a time: "Tomorrow" moves it to that time tomorrow.
        if next == .tomorrow, let words, words.hour != nil, words.dayOffset == nil {
            apply(words, offset: 1, today: today, now: now, morning: QuickWhen.noMorning)
            whenByHand = true
            return
        }
        let soon = now.addingTimeInterval(60)
        if next == .pick, picked < soon { picked = DayMoves.roundedUp(soon) }
        when = next
        whenByHand = true
    }

    mutating func choose(minutes next: Int) {
        minutes = next
        ownMinutes = next
    }

    mutating func choose(picked next: Date) {
        picked = next
        whenByHand = true
    }

    /// The words belong to the title after all.
    mutating func keepAsTyped() {
        asTyped = true
        isHeld = false
        words = nil
        minutes = ownMinutes
        if !whenByHand { when = .none }
    }

    /// One is on the day and the text is empty: a chip he tapped stays for the next one, words do not.
    mutating func added() {
        words = nil
        isHeld = false
        asTyped = false
        minutes = ownMinutes
        if !whenByHand { when = .none }
    }
}
