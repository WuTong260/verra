import Foundation
import Security

public protocol HostStore: Sendable {
    func loadHosts() throws -> [PairedHost]
    func saveHosts(_ hosts: [PairedHost]) throws
}

public enum KeychainStoreError: Error, Equatable, Sendable {
    case osStatus(OSStatus)
    case encodingFailed
}

/// Persists paired Mac hosts and their owner passes in Apple Keychain
/// (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), never in plain UserDefaults.
public final class KeychainHostStore: HostStore, Sendable {
    private let service: String
    private let account: String

    public init(service: String = "com.verra.ipad.hosts", account: String = "paired-hosts-v1") {
        self.service = service
        self.account = account
    }

    public func loadHosts() throws -> [PairedHost] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return []
        }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainStoreError.osStatus(status)
        }
        return try JSONDecoder().decode([PairedHost].self, from: data)
    }

    public func saveHosts(_ hosts: [PairedHost]) throws {
        let data = try JSONEncoder().encode(hosts)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            for (k, v) in attributes { addQuery[k] = v }
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainStoreError.osStatus(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw KeychainStoreError.osStatus(updateStatus)
        }
    }
}

/// Thread-safe in-memory store for unit tests and SwiftUI previews.
public final class InMemoryHostStore: HostStore, @unchecked Sendable {
    private let lock = NSLock()
    private var hosts: [PairedHost]

    public init(initial: [PairedHost] = []) {
        self.hosts = initial
    }

    public func loadHosts() throws -> [PairedHost] {
        lock.lock()
        defer { lock.unlock() }
        return hosts
    }

    public func saveHosts(_ hosts: [PairedHost]) throws {
        lock.lock()
        defer { lock.unlock() }
        self.hosts = hosts
    }
}
