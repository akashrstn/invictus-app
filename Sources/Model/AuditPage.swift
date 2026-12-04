import Foundation

/// N7: one page of the audit log (GET /app/v1/audit), newest first.
struct AuditPage: Decodable, Equatable {
    let rows: [AuditRow]
    /// More rows are older than this page.
    let more: Bool
    /// Pass back as `before` for the next page.
    let before: String?

    enum CodingKeys: String, CodingKey { case rows, more, before }

    init(rows: [AuditRow], more: Bool = false, before: String? = nil) {
        self.rows = rows
        self.more = more
        self.before = before
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rows = (try? c.decodeIfPresent([AuditRow].self, forKey: .rows)) ?? []
        more = (try? c.decodeIfPresent(Bool.self, forKey: .more)) ?? false
        before = try? c.decodeIfPresent(String.self, forKey: .before)
    }
}

/// One thing that was done: when, by whom, a plain line, what it was about, and the action that
/// undoes it where one exists (today only a capture's filing: undo_capture).
struct AuditRow: Decodable, Equatable, Identifiable {
    let id: String
    let at: String
    let who: String
    let line: String
    let detail: String?
    let undoCaptureId: String?

    init(id: String, at: String, who: String, line: String, detail: String? = nil, undoCaptureId: String? = nil) {
        self.id = id
        self.at = at
        self.who = who
        self.line = line
        self.detail = detail
        self.undoCaptureId = undoCaptureId
    }

    enum CodingKeys: String, CodingKey { case id, at, who, line, detail, undo }
    private struct Undo: Decodable {
        let type: String
        let data: [String: String]?
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        at = (try? c.decodeIfPresent(String.self, forKey: .at)) ?? ""
        who = (try? c.decodeIfPresent(String.self, forKey: .who)) ?? ""
        line = (try? c.decodeIfPresent(String.self, forKey: .line)) ?? ""
        detail = try? c.decodeIfPresent(String.self, forKey: .detail)
        let undo = try? c.decodeIfPresent(Undo.self, forKey: .undo)
        // Only an undo the app knows how to send is offered.
        undoCaptureId = undo?.type == "undo_capture" ? undo?.data?["captureId"] ?? undo?.data?["capture_id"] : nil
    }

    /// "Thu 3 Dec, 21:14" in London time.
    var when: String {
        guard let date = ISOTime.parse(at) else { return at }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.timeZone = TimeZone(identifier: "Europe/London")
        f.dateFormat = "EEE d MMM, HH:mm"
        return f.string(from: date)
    }
}
