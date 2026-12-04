import Foundation
#if canImport(UIKit)
import UIKit
#endif

// Compiled into the app, the widget and the share extension (N6 tasks 4 to 6).

/// One capture waiting to reach the server: written by the share extension, the capture intent
/// or the + sheet (for a photo, which must be uploaded first), and drained by the app.
struct OutboxEntry: Codable, Equatable, Identifiable {
    /// The capture id the server keeps: the same id twice is one capture.
    var id: String
    /// thought, task, text, link, screenshot, photo, or "image" (the app reads its text and picks
    /// screenshot or photo when it drains it).
    var type: String
    var text: String?
    var url: String?
    var area: String?
    /// The image's file name next to the entry, if it has one.
    var imageFile: String?
    /// Set once the image is uploaded, so a retry never uploads it twice.
    var uploadName: String?
    var createdAt: Date
}

/// A folder of small JSON files, one per capture, with any image beside it. It lives in the App
/// Group container when the signature grants one, so the share extension and the app share it;
/// otherwise each process falls back to its own Application Support folder (then the share
/// extension cannot reach the app's queue, and says so).
struct CaptureOutbox {
    static let appGroup = "group.io.github.akashrstn.invictus"
    static let folderName = "Captures"

    let folder: URL

    init(folder: URL) {
        self.folder = folder
    }

    /// The App Group's folder, or nil when the App Group is not granted.
    static var sharedFolder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(folderName, isDirectory: true)
    }

    /// The process's own folder: used when there is no App Group.
    static var localFolder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent(folderName, isDirectory: true)
    }

    /// The shared outbox when there is an App Group, else the local one.
    static var standard: CaptureOutbox { CaptureOutbox(folder: sharedFolder ?? localFolder) }

    /// True when the share extension and the app see the same folder.
    static var isShared: Bool { sharedFolder != nil }

    // MARK: - Writing

    /// Saves a capture, and its image if it has one. Returns the saved entry.
    @discardableResult
    func add(type: String, text: String? = nil, url: String? = nil, area: String? = nil,
             image: Data? = nil, imageExtension: String = "jpg", id: String = UUID().uuidString.lowercased(),
             now: Date = Date()) throws -> OutboxEntry {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var entry = OutboxEntry(id: id, type: type, text: text, url: url, area: area, imageFile: nil,
                                uploadName: nil, createdAt: now)
        if let image {
            let name = "\(id).\(imageExtension)"
            try image.write(to: folder.appendingPathComponent(name), options: .atomic)
            entry.imageFile = name
        }
        try save(entry)
        return entry
    }

    /// Writes an entry's file (the JSON is written last, so a half-saved capture is never listed).
    func save(_ entry: OutboxEntry) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(entry)
        try data.write(to: folder.appendingPathComponent("\(entry.id).json"), options: .atomic)
    }

    // MARK: - Reading

    /// Every waiting capture, oldest first. A file that cannot be read is left where it is.
    func entries() -> [OutboxEntry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entries = files.filter { $0.pathExtension == "json" }.compactMap { url -> OutboxEntry? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(OutboxEntry.self, from: data)
        }
        return entries.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }

    func imageData(for entry: OutboxEntry) -> Data? {
        guard let name = entry.imageFile else { return nil }
        return try? Data(contentsOf: folder.appendingPathComponent(name))
    }

    /// Takes a capture out once it is safely in the app's action queue.
    func remove(_ entry: OutboxEntry) {
        let manager = FileManager.default
        try? manager.removeItem(at: folder.appendingPathComponent("\(entry.id).json"))
        if let name = entry.imageFile {
            try? manager.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    var count: Int { entries().count }
}

#if canImport(UIKit)
/// A capture's image as it is sent: JPEG, at most 2000 px on its long side (design note: the phone
/// resizes before upload; the server takes at most 8 MB), and under 1 MB (N7: the server copies it
/// as it is into the vault for the summariser, and that copy must be under 1 MB).
enum CaptureImage {
    static let maxPixels: CGFloat = 2000
    static let maxBytes = 1_000_000
    private static let qualities: [CGFloat] = [0.8, 0.65, 0.5, 0.35]

    static func prepare(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > 0 else { return nil }
        var scale = min(1, maxPixels / longest)
        var last: Data? = nil
        // Lower the quality first, then the size, until the JPEG is under 1 MB.
        for _ in 0..<6 {
            let target = CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: target))
            }
            for quality in qualities {
                guard let jpeg = resized.jpegData(compressionQuality: quality) else { return nil }
                last = jpeg
                if jpeg.count < maxBytes { return jpeg }
            }
            scale *= 0.75
        }
        return last
    }
}
#endif
