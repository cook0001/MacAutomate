import Foundation
import Security

public struct VaultCredential: Codable, Equatable, Sendable {
    public var name: String
    public var username: String
    public var password: String
    public var notes: String

    public init(name: String, username: String = "", password: String = "", notes: String = "") {
        self.name = name
        self.username = username
        self.password = password
        self.notes = notes
    }
}

public struct VaultCredentialSummary: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    public var label: String

    public init(name: String, label: String = "") {
        self.name = name
        self.label = label
    }
}

public enum KeychainVaultService {
    public static let defaultService = "com.macautomate.vault"

    public static func save(_ credential: VaultCredential, service: String = defaultService) throws {
        let trimmedName = credential.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw NSError(domain: "KeychainVault", code: 400, userInfo: [NSLocalizedDescriptionKey: "Credential name cannot be empty"])
        }

        let payload = VaultCredential(name: trimmedName, username: credential.username, password: credential.password, notes: credential.notes)
        let data = try JSONEncoder().encode(payload)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: trimmedName,
            kSecAttrSynchronizable as String: kCFBooleanFalse!
        ]
        let updates: [String: Any] = [
            kSecAttrLabel as String: credential.username,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, updates as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(updateStatus),
                userInfo: [NSLocalizedDescriptionKey: "Keychain update failed (status \(updateStatus))"]
            )
        }

        var attrs = query
        for (k, v) in updates { attrs[k] = v }
        let addStatus = SecItemAdd(attrs as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(addStatus),
                userInfo: [NSLocalizedDescriptionKey: "Keychain save failed (status \(addStatus))"]
            )
        }
    }

    public static func load(named name: String, service: String = defaultService) -> VaultCredential? {
        try? loadStrict(named: name, service: service)
    }

    public static func loadStrict(named name: String, service: String = defaultService) throws -> VaultCredential? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: trimmedName,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: "Keychain read failed for '\(trimmedName)' (status \(status))"]
            )
        }
        guard let data = result as? Data else { return nil }
        if let decoded = try? JSONDecoder().decode(VaultCredential.self, from: data) {
            return decoded
        }
        if let rawText = String(data: data, encoding: .utf8) {
            return VaultCredential(name: trimmedName, password: rawText)
        }
        return nil
    }

    public static func listCredentials(service: String = defaultService) -> [VaultCredentialSummary] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let items = result as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let account = item[kSecAttrAccount as String] as? String, !account.isEmpty else { return nil }
            let label = (item[kSecAttrLabel as String] as? String) ?? ""
            return VaultCredentialSummary(name: account, label: label)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    @discardableResult
    public static func delete(named name: String, service: String = defaultService) -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: trimmedName
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// Resolves a credential secret when an explicit password uses `vault:Name` or a named credential is supplied.
    /// Throws if a requested vault reference cannot be found instead of leaking `vault:Name` as a plaintext password.
    public static func resolveSecret(
        explicitSecret: String,
        credentialName: String,
        service: String = defaultService
    ) throws -> (username: String?, password: String) {
        if explicitSecret.hasPrefix("vault:") {
            let refName = String(explicitSecret.dropFirst("vault:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !refName.isEmpty, let cred = try loadStrict(named: refName, service: service) else {
                throw FlowRuntimeError("Credential '\(refName)' not found in Keychain Vault")
            }
            return (cred.username.isEmpty ? nil : cred.username, cred.password)
        }

        let trimmedCred = credentialName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCred.isEmpty {
            guard let cred = try loadStrict(named: trimmedCred, service: service) else {
                throw FlowRuntimeError("Credential '\(trimmedCred)' not found in Keychain Vault")
            }
            return (cred.username.isEmpty ? nil : cred.username, explicitSecret.isEmpty ? cred.password : explicitSecret)
        }

        return (nil, explicitSecret)
    }
}
