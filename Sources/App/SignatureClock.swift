import Foundation

/// A free Apple ID signs the app for 7 days; SideStore has to refresh it before then.
/// Given when the signature runs out, this says how many days are left and when to warn.
struct SignatureClock: Equatable {
    static let lifetimeDays = 7
    /// Warn with this many days or fewer left: from day 5 of 7.
    static let warningDays = 2
    private static let day: TimeInterval = 86_400

    let expiry: Date

    /// Whole days left, a part day counting as one; 0 at or after expiry.
    func daysLeft(now: Date) -> Int {
        let seconds = expiry.timeIntervalSince(now)
        if seconds <= 0 { return 0 }
        return Int((seconds / SignatureClock.day).rounded(.up))
    }

    func isWarning(now: Date) -> Bool {
        daysLeft(now: now) <= SignatureClock.warningDays
    }

    /// Seven segments, the last `daysLeft` of them true (still to come).
    func strip(now: Date) -> [Bool] {
        let left = min(daysLeft(now: now), SignatureClock.lifetimeDays)
        let used = SignatureClock.lifetimeDays - left
        return (0..<SignatureClock.lifetimeDays).map { $0 >= used }
    }

    /// "By Fri 4 Dec".
    func byLabel(timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE d MMM"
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
