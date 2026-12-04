import Foundation

/// Night 14: the fixture server's GET /app/v1/money answer. Every figure and name is invented, and
/// the dates move with today so the late and near chips always show.
enum FixtureMoney {
    static func londonToday(_ now: Date) -> String { MoneyFormat.today(now) }

    static func payload(today: String) -> [String: Any] {
        func day(_ offset: Int) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_GB")
            f.calendar = Calendar(identifier: .gregorian)
            f.timeZone = TimeZone(identifier: "UTC")
            f.dateFormat = "yyyy-MM-dd"
            guard let base = f.date(from: today) else { return today }
            return f.string(from: base.addingTimeInterval(TimeInterval(offset) * 86_400))
        }
        let categories: [[String: Any]] = [
            ["category": "groceries", "spent_pence": 12000],
            ["category": "eating out", "spent_pence": 6000],
            ["category": "transport", "spent_pence": 5000],
            ["category": "bills", "spent_pence": 4500],
            ["category": "health", "spent_pence": 2500],
            ["category": "unknown", "spent_pence": 1050],
        ]
        let accounts: [[String: Any]] = [
            ["name": "Invented current", "spent_pence": 18000],
            ["name": "Invented card", "spent_pence": 9050],
            ["name": "Apple Pay", "spent_pence": 4000],
        ]
        let bills: [[String: Any]] = [
            ["id": "fixture-phone", "name": "Phone bill", "amount_pence": 2000, "due": day(2), "his_date": day(0), "show_on": day(0)],
            ["id": "fixture-gym", "name": "Gym membership", "amount_pence": 2500, "due": day(3), "his_date": NSNull(), "show_on": day(3)],
            ["id": "fixture-rent", "name": "Rent", "amount_pence": 60000, "due": day(11), "his_date": NSNull(), "show_on": day(11)],
        ]
        let late: [[String: Any]] = [
            ["shift_day": day(-19), "expected_by": day(-5), "amount_pence": 12000, "days_late": 5],
        ]
        let expected: [[String: Any]] = [
            ["shift_day": day(-8), "expected_by": day(6), "amount_pence": 18000],
        ]
        let lisa: [String: Any] = ["month": String(today.prefix(7)), "amount_pence": 250000]
        let names: [String] = ["groceries", "eating out", "transport", "bills", "health", "unknown"]
        var payload: [String: Any] = [:]
        payload["month"] = String(today.prefix(7))
        payload["spent_pence"] = 31050
        payload["in_pence"] = 48000
        payload["by_category"] = categories
        payload["by_account"] = accounts
        payload["categories"] = names
        payload["unknown_share"] = 0.05
        payload["lisa"] = lisa
        payload["bills"] = bills
        payload["late_pay"] = late
        payload["expected_pay"] = expected
        return payload
    }
}
