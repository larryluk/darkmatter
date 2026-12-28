import Foundation
import Security

public protocol SecretStore: AnyObject {
    func set(_ value: String, account: String) -> Bool
    func get(account: String) -> String?
    func delete(account: String)
}

public final class KeychainSecretStore: SecretStore {
    public let service: String

    public init(service: String = "com.darkmatter.macos") {
        self.service = service
    }

    private func baseQuery(_ account: String) -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    public func get(account: String) -> String? {
        var q = baseQuery(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let st = SecItemCopyMatching(q as CFDictionary, &out)
        guard st == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    public func set(_ value: String, account: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        let q = baseQuery(account)
        let attrs: [String: Any] = [kSecValueData as String: data]
        let up = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if up == errSecSuccess { return true }
        if up == errSecItemNotFound {
            var nq = q
            nq[kSecValueData as String] = data
            nq[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            return SecItemAdd(nq as CFDictionary, nil) == errSecSuccess
        }
        return false
    }

    public func delete(account: String) {
        _ = SecItemDelete(baseQuery(account) as CFDictionary)
    }
}

public final class MemorySecretStore: SecretStore {
    private var map: [String: String] = [:]
    public init() {}
    public func set(_ value: String, account: String) -> Bool {
        map[account] = value
        return true
    }
    public func get(account: String) -> String? { map[account] }
    public func delete(account: String) { map.removeValue(forKey: account) }
    public func allAccounts() -> [String] { Array(map.keys) }
}
