import Foundation

/// GET /app/v1/money: totals and categories only (server src/money/plan.js). No merchant, no
/// single payment and no account detail ever comes down. Every list is optional on the wire, so
/// an older server that lacks one decodes as empty.
struct MoneyPayload: Codable, Equatable {
    struct Category: Codable, Equatable {
        var category: String
        var spentPence: Int
    }

    struct Account: Codable, Equatable {
        var name: String
        var spentPence: Int
    }

    struct Bill: Codable, Equatable {
        var id: String
        var name: String
        var amountPence: Int
        /// The next due date (yyyy-MM-dd).
        var due: String?
        /// His own pay-by date for this cycle, when he set one.
        var hisDate: String?
        /// The date to show it on: his date, else the due date.
        var showOn: String?
    }

    struct Pay: Codable, Equatable {
        var shiftDay: String
        var expectedBy: String
        var amountPence: Int?
        /// Set on late pay only.
        var daysLate: Int?
    }

    struct Lisa: Codable, Equatable {
        var month: String
        var amountPence: Int
    }

    /// The bank balance (Starling), when the server holds a token that may read it.
    struct Balance: Codable, Equatable {
        var pence: Int
        /// When the server last read it (ISO time).
        var at: String?
    }

    /// A Starling Space: a savings goal (with its target when set) or a spending space.
    struct Space: Codable, Equatable {
        var name: String
        var kind: String
        var pence: Int
        var targetPence: Int?
    }

    struct Spaces: Codable, Equatable {
        var at: String?
        var items: [Space]
    }

    /// One saving total a day (all savings Spaces together).
    struct Saved: Codable, Equatable {
        var day: String
        var pence: Int
    }

    var month: String
    var spentPence: Int
    var inPence: Int
    var balance: Balance?
    var spaces: Spaces?
    var saved: [Saved]
    var byCategory: [Category]
    var byAccount: [Account]
    var unknownShare: Double
    var lisa: Lisa?
    var bills: [Bill]
    var latePay: [Pay]
    var expectedPay: [Pay]

    init(month: String, spentPence: Int, inPence: Int, byCategory: [Category] = [], byAccount: [Account] = [],
         unknownShare: Double = 0, lisa: Lisa? = nil, bills: [Bill] = [], latePay: [Pay] = [], expectedPay: [Pay] = [],
         balance: Balance? = nil, spaces: Spaces? = nil, saved: [Saved] = []) {
        self.balance = balance
        self.spaces = spaces
        self.saved = saved
        self.month = month
        self.spentPence = spentPence
        self.inPence = inPence
        self.byCategory = byCategory
        self.byAccount = byAccount
        self.unknownShare = unknownShare
        self.lisa = lisa
        self.bills = bills
        self.latePay = latePay
        self.expectedPay = expectedPay
    }

    enum CodingKeys: String, CodingKey {
        case month, spentPence, inPence, balance, spaces, saved, byCategory, byAccount, unknownShare, lisa, bills, latePay, expectedPay
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        month = try c.decode(String.self, forKey: .month)
        spentPence = try c.decode(Int.self, forKey: .spentPence)
        inPence = try c.decodeIfPresent(Int.self, forKey: .inPence) ?? 0
        balance = try? c.decodeIfPresent(Balance.self, forKey: .balance)
        spaces = try? c.decodeIfPresent(Spaces.self, forKey: .spaces)
        saved = (try? c.decodeIfPresent([Saved].self, forKey: .saved)) ?? []
        byCategory = (try? c.decodeIfPresent([Category].self, forKey: .byCategory)) ?? []
        byAccount = (try? c.decodeIfPresent([Account].self, forKey: .byAccount)) ?? []
        unknownShare = (try? c.decodeIfPresent(Double.self, forKey: .unknownShare)) ?? 0
        lisa = try? c.decodeIfPresent(Lisa.self, forKey: .lisa)
        bills = (try? c.decodeIfPresent([Bill].self, forKey: .bills)) ?? []
        latePay = (try? c.decodeIfPresent([Pay].self, forKey: .latePay)) ?? []
        expectedPay = (try? c.decodeIfPresent([Pay].self, forKey: .expectedPay)) ?? []
    }

    static func decode(_ data: Data) throws -> MoneyPayload {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(MoneyPayload.self, from: data)
    }
}

/// One row of the Money timeline: late pay first, then bills and expected pay in date order.
struct MoneyTimelineItem: Identifiable, Equatable {
    enum Kind: Equatable { case latePay, bill, pay }

    let id: String
    let kind: Kind
    let title: String
    /// The chip: "Late 5 days" or a date such as "Fri 4 Dec".
    let chip: String
    /// Late, or due within 3 days: the outlined crimson chip.
    let warns: Bool
    /// Signed pence (pay in is positive, a bill negative); nil when there is no sum (no pay rate set).
    let amountPence: Int?
}

enum MoneyTimeline {
    /// Days ahead within which a date is drawn as the crimson chip.
    static let nearDays = 3

    static func items(_ payload: MoneyPayload, today: String) -> [MoneyTimelineItem] {
        // Late shift pay is one row, however many shifts: a list of fifteen identical rows pushed
        // everything else off the screen (6 Dec 2026). The chip counts from the oldest.
        var late: [MoneyTimelineItem] = []
        if let oldest = payload.latePay.map({ $0.daysLate ?? 0 }).max() {
            let count = payload.latePay.count
            let sum = payload.latePay.compactMap { positive($0.amountPence) }.reduce(0, +)
            late = [MoneyTimelineItem(id: "late-shift-pay", kind: .latePay,
                                      title: count == 1 ? "Shift pay" : "Shift pay, \(count) shifts",
                                      chip: "Late \(oldest) day\(oldest == 1 ? "" : "s")", warns: true,
                                      amountPence: sum > 0 ? sum : nil)]
        }
        // Today and each row's date are read once, for the chip and the crimson rule together
        // (a formatter read costs far more than the rest of a row).
        let start = MoneyFormat.date(today)
        func chip(_ date: String) -> (text: String, warns: Bool) {
            guard let read = MoneyFormat.date(date) else { return (date, false) }
            return (MoneyFormat.day(read), start.map { MoneyFormat.days(from: $0, to: read) <= nearDays } ?? false)
        }
        var dated: [(date: String, order: Int, item: MoneyTimelineItem)] = []
        for (index, bill) in payload.bills.enumerated() {
            guard let date = bill.showOn ?? bill.hisDate ?? bill.due else { continue }
            let shown = chip(date)
            dated.append((date, index, MoneyTimelineItem(
                id: "bill-\(bill.id)", kind: .bill, title: bill.name, chip: shown.text,
                warns: shown.warns, amountPence: -bill.amountPence)))
        }
        for (index, pay) in payload.expectedPay.enumerated() {
            let shown = chip(pay.expectedBy)
            dated.append((pay.expectedBy, 1000 + index, MoneyTimelineItem(
                id: "pay-\(pay.shiftDay)-\(index)", kind: .pay, title: "Expected pay", chip: shown.text,
                warns: shown.warns, amountPence: positive(pay.amountPence))))
        }
        dated.sort { $0.date != $1.date ? $0.date < $1.date : $0.order < $1.order }
        return late + dated.map(\.item)
    }

    /// A date already past or within `nearDays` of today.
    static func warns(_ date: String, today: String) -> Bool {
        guard let days = MoneyFormat.daysBetween(today, date) else { return false }
        return days <= nearDays
    }

    private static func positive(_ pence: Int?) -> Int? {
        guard let pence, pence > 0 else { return nil }
        return pence
    }
}

/// Pounds and dates as the Money screens write them.
enum MoneyFormat {
    private static let utc = TimeZone(identifier: "UTC")!
    private static let london = TimeZone(identifier: "Europe/London")!

    private static func formatter(_ format: String, zone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = zone
        f.dateFormat = format
        return f
    }

    private static let key = formatter("yyyy-MM-dd", zone: utc)
    private static let shortDay = formatter("EEE d MMM", zone: utc)
    private static let monthName = formatter("MMMM", zone: utc)
    private static let longDay = formatter("d MMMM", zone: utc)
    private static let todayKey = formatter("yyyy-MM-dd", zone: london)
    private static let clock = formatter("HH:mm", zone: london)
    private static let updatedDay = formatter("EEE d MMM", zone: london)

    /// 123456 -> "£1,234.56"; whole pounds drop the pence ("£520"). `signed` adds + or −.
    static func pounds(_ pence: Int, signed: Bool = false) -> String {
        let p = abs(pence)
        let whole = p / 100
        let rest = p % 100
        var digits = String(whole)
        var grouped = ""
        while digits.count > 3 {
            grouped = "," + String(digits.suffix(3)) + grouped
            digits = String(digits.dropLast(3))
        }
        grouped = digits + grouped
        let text = rest == 0 ? "£\(grouped)" : "£\(grouped).\(rest < 10 ? "0" : "")\(rest)"
        if signed { return (pence < 0 ? "−" : "+") + text }
        return pence < 0 ? "−" + text : text
    }

    /// "2026-12-04" -> "Fri 4 Dec".
    static func day(_ key: String) -> String {
        guard let read = date(key) else { return key }
        return day(read)
    }

    /// A yyyy-MM-dd key as a date, nil when it is not one. With the two below it lets a row read
    /// its date once and use it twice.
    static func date(_ key: String) -> Date? { Self.key.date(from: key) }

    /// "Fri 4 Dec" for a date read by `date`.
    static func day(_ date: Date) -> String { shortDay.string(from: date) }

    /// Whole days from one date read by `date` to another.
    static func days(from: Date, to: Date) -> Int { Int((to.timeIntervalSince(from) / 86_400).rounded()) }

    /// "2026-12" -> "December".
    static func month(_ month: String) -> String {
        guard let date = key.date(from: month + "-01") else { return month }
        return monthName.string(from: date)
    }

    /// "2026-12" -> "1 December" (the LISA figure's date).
    static func firstOfMonth(_ month: String) -> String {
        guard let date = key.date(from: month + "-01") else { return month }
        return longDay.string(from: date)
    }

    /// Today's London calendar date as yyyy-MM-dd (money uses midnight, not the planner's 04:00).
    static func today(_ now: Date) -> String { todayKey.string(from: now) }

    /// "2026-12-06", 30 -> "2026-11-06".
    static func dayString(daysBefore days: Int, today: String) -> String {
        guard let date = key.date(from: today) else { return today }
        return key.string(from: date.addingTimeInterval(-Double(days) * 86_400))
    }

    static func daysBetween(_ from: String, _ to: String) -> Int? {
        guard let a = date(from), let b = date(to) else { return nil }
        return days(from: a, to: b)
    }

    /// "Updated today at 08:10", "Updated yesterday at 21:40", "Updated Mon 30 Nov at 09:00".
    static func updated(_ at: Date, now: Date) -> String {
        let time = clock.string(from: at)
        let then = todayKey.string(from: at)
        let today = todayKey.string(from: now)
        if then == today { return "Updated today at \(time)" }
        if daysBetween(then, today) == 1 { return "Updated yesterday at \(time)" }
        return "Updated \(updatedDay.string(from: at)) at \(time)"
    }

    /// "last read yesterday at 21:40" when the server read the bank more than half an hour before
    /// the phone asked; nil while the reading is fresh or its time is not known.
    static func lastRead(_ text: String?, fetchedAt: Date?, now: Date) -> String? {
        guard let text, let read = ISOTime.parse(text), let fetchedAt,
              fetchedAt.timeIntervalSince(read) > 30 * 60 else { return nil }
        return "last read" + String(updated(read, now: now).dropFirst("Updated".count))
    }

    /// "unknown" -> "Unknown", "eating out" -> "Eating out".
    static func category(_ name: String) -> String {
        name.prefix(1).uppercased() + String(name.dropFirst())
    }
}
