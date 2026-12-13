import Foundation
import Security

/// Where the session and this Mac's identifier are kept.
public protocol SecretStore: Sendable {
    func read(_ key: String) -> Data?
    /// nil removes it.
    func write(_ key: String, _ value: Data?)
}

public struct KeychainStore: SecretStore {
    let service: String

    public init(service: String = "app.boardlight.mac") {
        self.service = service
    }

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
    }

    public func read(_ key: String) -> Data? {
        var request = query(key)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        return SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess ? result as? Data : nil
    }

    public func write(_ key: String, _ value: Data?) {
        SecItemDelete(query(key) as CFDictionary)
        guard let value else { return }
        var item = query(key)
        item[kSecValueData as String] = value
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}

/// For tests and previews.
public final class MemoryStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    public init() {}
    public func read(_ key: String) -> Data? { lock.withLock { values[key] } }
    public func write(_ key: String, _ value: Data?) { lock.withLock { values[key] = value } }
}
