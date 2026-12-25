import Foundation

/// A free Apple ID signs the app for 7 days; SideStore has to refresh it before then.
/// Given when the signature runs out, this says how many days are left and when to warn.
struct SignatureClock: Equatable {
    static let lifetimeDays = 7
    /// Warn with this many days or fewer left: from day 5 of 7.
    static let warningDays = 2
    private static let day: TimeInterval = 86_400

    let expiry: Date

    /// Days on the calendar, so the number agrees with the date beside it: 1 the day before, 0 on the
    /// day it runs out and after.
    func daysLeft(now: Date, timeZone: TimeZone = .current) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let from = calendar.startOfDay(for: now), to = calendar.startOfDay(for: expiry)
        return max(0, calendar.dateComponents([.day], from: from, to: to).day ?? 0)
    }

    func isWarning(now: Date, timeZone: TimeZone = .current) -> Bool {
        daysLeft(now: now, timeZone: timeZone) <= SignatureClock.warningDays
    }

    /// The card's large word and the words after it: "3" "days until the app needs refreshing".
    func headline(now: Date, timeZone: TimeZone = .current) -> (lead: String, rest: String) {
        if now >= expiry { return ("Now", "The App Needs Refreshing") }
        switch daysLeft(now: now, timeZone: timeZone) {
        case 0: return ("Today", "The App Needs Refreshing")
        case 1: return ("Tomorrow", "The App Needs Refreshing")
        case let days: return ("\(days)", "Days Until the App Needs Refreshing")
        }
    }

    /// Seven segments, the last `daysLeft` of them true (still to come).
    func strip(now: Date, timeZone: TimeZone = .current) -> [Bool] {
        let left = min(daysLeft(now: now, timeZone: timeZone), SignatureClock.lifetimeDays)
        let used = SignatureClock.lifetimeDays - left
        return (0..<SignatureClock.lifetimeDays).map { $0 >= used }
    }

    /// "By Fri 4 Dec, 10:00".
    func byLabel(timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE d MMM, HH:mm"
        return "By " + formatter.string(from: expiry)
    }

    // MARK: - Where the expiry comes from

    /// The `ExpirationDate` in an embedded.mobileprovision: a plist wrapped in a CMS signature.
    static func expiry(fromProvision data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        let plist = try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil)
        return (plist as? [String: Any])?["ExpirationDate"] as? Date
    }

    /// No profile: the executable's modification date (the install or refresh) plus 7 days.
    static func fallback(executableDate: Date) -> SignatureClock {
        SignatureClock(expiry: executableDate.addingTimeInterval(TimeInterval(lifetimeDays) * day))
    }

    /// The profile's expiry when the bundle has one, else the fallback. Nil if neither can be read.
    static func forBundle(_ bundle: Bundle) -> SignatureClock? {
        if let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: url),
           let date = expiry(fromProvision: data) {
            return SignatureClock(expiry: date)
        }
        guard let executable = bundle.executableURL,
              let attributes = try? FileManager.default.attributesOfItem(atPath: executable.path),
              let modified = attributes[.modificationDate] as? Date else { return nil }
        return fallback(executableDate: modified)
    }
}
