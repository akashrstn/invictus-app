import Foundation

// Compiled into the app, the widget and the share extension.

/// The folder the app shares with its widget and share sheet. SideStore signs the App Group with the
/// team's id on its end, and iOS answers only to that name, so the name is read from the signature.
enum AppGroup {
    static let plainName = "group.io.github.akashrstn.invictus"

    static let name: String = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return plainName }
        return name(fromProvision: data) ?? plainName
    }()

    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name)
    }

    /// The group in an embedded.mobileprovision that is the app's own, with or without an ending.
    static func name(fromProvision data: Data) -> String? {
        let rights = Provision.plist(data)?["Entitlements"] as? [String: Any]
        let groups = rights?["com.apple.security.application-groups"] as? [String] ?? []
        return groups.first { $0 == plainName } ?? groups.first { $0.hasPrefix(plainName + ".") }
    }
}

/// An embedded.mobileprovision: a plist wrapped in a CMS signature.
enum Provision {
    static func plist(_ data: Data) -> [String: Any]? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        return (try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil)) as? [String: Any]
    }
}
