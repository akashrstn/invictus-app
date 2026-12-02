import Foundation
import Security

/// The device token lives in the Keychain as a generic password, never in the SwiftData store.
enum Keychain {
    static let service = "io.github.akashrstn.invictus"
    static let tokenAccount = "core-token"

    private static func query(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    /// Replaces the item. Readable after the first unlock, so a sync in the background can use it.
    @discardableResult
    static func save(_ value: String, account: String = tokenAccount) -> Bool {
        let base = query(account: account)
        SecItemDelete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func read(account: String = tokenAccount) -> String? {
        var search = query(account: account)
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// True when the item is gone afterwards, whether or not it was there.
    @discardableResult
    static func delete(account: String = tokenAccount) -> Bool {
        let status = SecItemDelete(query(account: account) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

/// The token the API client sends. It is kept in memory for the session and written to the
/// Keychain; the memory copy keeps a session going where the Keychain is not available
/// (an unsigned simulator build, the unit-test host).
final class TokenStore: @unchecked Sendable {
    private let lock = NSLock()
    private let useKeychain: Bool
    private var cached: String?

    init(useKeychain: Bool = true) {
        self.useKeychain = useKeychain
        self.cached = useKeychain ? Keychain.read() : nil
    }

    var token: String? {
        lock.lock()
        defer { lock.unlock() }
        return cached
    }

    /// False when the Keychain refused it (the token is still kept for this session).
    @discardableResult
    func save(_ token: String) -> Bool {
        lock.lock()
        cached = token
        lock.unlock()
        return useKeychain ? Keychain.save(token) : true
    }

    func clear() {
        lock.lock()
        cached = nil
        lock.unlock()
        if useKeychain { Keychain.delete() }
    }
}
