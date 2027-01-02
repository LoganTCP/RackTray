import Foundation
import Security

public enum SecretKey: String, Sendable, CaseIterable {
    case proxmoxTokenSecret = "proxmox.apiTokenSecret"
    case ripperAPIKey = "ripper.apiKey"
    case handBrakeAPIKey = "handbrake.apiKey"
}

public protocol SecretStoring: Sendable {
    func save(_ value: String, forAccount account: String) throws
    func load(forAccount account: String) throws -> String?
    func delete(forAccount account: String) throws

    func save(_ value: String, for key: SecretKey) throws
    func load(for key: SecretKey) throws -> String?
    func delete(for key: SecretKey) throws
}

public extension SecretStoring {
    func save(_ value: String, for key: SecretKey) throws {
        try save(value, forAccount: key.rawValue)
    }

    func load(for key: SecretKey) throws -> String? {
        try load(forAccount: key.rawValue)
    }

    func delete(for key: SecretKey) throws {
        try delete(forAccount: key.rawValue)
    }
}

public enum KeychainError: LocalizedError, Equatable, Sendable {
    case encodingFailed
    case unexpectedStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Failed to encode secret as UTF-8."
        case .unexpectedStatus(let status):
            if let message = SecCopyErrorMessageString(status, nil) as String? {
                return "Keychain error (\(status)): \(message)"
            }
            return "Keychain error (status: \(status))."
        }
    }
}

public final class KeychainStore: SecretStoring, Sendable {
    public let service: String
    private let legacyService: String?

    public init(service: String = "com.racktray.hud", legacyService: String? = "com.proxmon.hud") {
        self.service = service
        self.legacyService = legacyService
    }

    public func save(_ value: String, forAccount account: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try delete(forAccount: account)
            return
        }

        guard let data = trimmed.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(addStatus)
            }
            return
        }

        throw KeychainError.unexpectedStatus(updateStatus)
    }

    public func load(forAccount account: String) throws -> String? {
        if let value = try loadItem(service: service, account: account) {
            return value
        }
        if let legacyService, legacyService != service,
           let migrated = try loadItem(service: legacyService, account: account) {
            return migrated
        }
        return nil
    }

    private func loadItem(service targetService: String, account: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: targetService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        if status == errSecItemNotFound {
            return nil
        }

        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }

        guard let data = item as? Data, let secret = String(data: data, encoding: .utf8) else {
            return nil
        }

        return secret
    }

    public func delete(forAccount account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}

/// Thread-safe in-memory secret store used for unit tests and previews.
public final class InMemorySecretStore: SecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String] = [:]

    public init() {}

    public func save(_ value: String, forAccount account: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            storage.removeValue(forKey: account)
        } else {
            storage[account] = trimmed
        }
    }

    public func load(forAccount account: String) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[account]
    }

    public func delete(forAccount account: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: account)
    }
}
