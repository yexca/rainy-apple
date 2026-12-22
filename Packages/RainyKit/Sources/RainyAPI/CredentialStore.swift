import Foundation
import Security

/// Keeps the signed-in accounts.
public protocol CredentialStore: Sendable {
    func credentials() throws(CredentialStoreError) -> [Credential]
    /// Adds an account or replaces the one with the same id.
    func save(_ credential: Credential) throws(CredentialStoreError)
    func remove(_ id: Credential.ID) throws(CredentialStoreError)
}

public enum CredentialStoreError: Error, Equatable, Sendable {
    /// The device was not unlocked since it started. The accounts are there and can be read later.
    case locked
    case failed(OSStatus)
}

/// Keeps every account as one item in the Keychain of this device: not synced, and readable while the device is locked,
/// for playback in the background.
public struct KeychainCredentialStore: CredentialStore {
    private let service: String
    private let accessGroup: String?
    private let keychain: Keychain

    /// - Parameters:
    ///   - service: Names the app's items.
    ///   - accessGroup: Shares the items with the app's extensions.
    public init(service: String, accessGroup: String? = nil) {
        self.init(service: service, accessGroup: accessGroup, keychain: .system)
    }

    init(service: String, accessGroup: String?, keychain: Keychain) {
        self.service = service
        self.accessGroup = accessGroup
        self.keychain = keychain
    }

    public func credentials() throws(CredentialStoreError) -> [Credential] {
        // The Keychain does not return the data of several items at once, so this asks for their names first.
        var query = items()
        query[kSecMatchLimit] = kSecMatchLimitAll
        query[kSecReturnAttributes] = true
        guard let found = try read(query) as? [[CFString: Any]] else { return [] }

        var credentials: [Credential] = []
        for case let account as String in found.map({ $0[kSecAttrAccount] }) {
            var query = items()
            query[kSecAttrAccount] = account
            query[kSecReturnData] = true
            // An item that cannot be decoded must not lock the user out of the other accounts.
            guard let data = try read(query) as? Data,
                  let credential = try? JSONDecoder().decode(Credential.self, from: data)
            else { continue }
            credentials.append(credential)
        }
        return credentials
    }

    public func save(_ credential: Credential) throws(CredentialStoreError) {
        guard let data = try? JSONEncoder().encode(credential) else { throw .failed(errSecParam) }
        let item = item(credential.id)
        let content: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = keychain.add(item.merging(content) { _, new in new })
        if status == errSecDuplicateItem { status = keychain.update(item, content) }
        try check(status)
    }

    public func remove(_ id: Credential.ID) throws(CredentialStoreError) {
        let status = keychain.delete(item(id))
        if status != errSecItemNotFound { try check(status) }
    }

    private func items() -> [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrSynchronizable: false,
            // On a Mac, the Keychain that works as on iOS.
            kSecUseDataProtectionKeychain: true,
        ]
        query[kSecAttrAccessGroup] = accessGroup
        return query
    }

    private func item(_ id: Credential.ID) -> [CFString: Any] {
        items().merging([kSecAttrAccount: id.uuidString]) { _, new in new }
    }

    private func read(_ query: [CFString: Any]) throws(CredentialStoreError) -> Any? {
        let (status, result) = keychain.copy(query)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return result
    }

    private func check(_ status: OSStatus) throws(CredentialStoreError) {
        switch status {
        case errSecSuccess: return
        case errSecInteractionNotAllowed: throw .locked
        default: throw .failed(status)
        }
    }
}

/// The Keychain functions. Tests replace them, because a test process may not use the Keychain.
struct Keychain: Sendable {
    var add: @Sendable ([CFString: Any]) -> OSStatus
    var copy: @Sendable ([CFString: Any]) -> (OSStatus, Any?)
    var update: @Sendable ([CFString: Any], [CFString: Any]) -> OSStatus
    var delete: @Sendable ([CFString: Any]) -> OSStatus

    static let system = Keychain(
        add: { SecItemAdd($0 as CFDictionary, nil) },
        copy: { query in
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            return (status, result)
        },
        update: { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) },
        delete: { SecItemDelete($0 as CFDictionary) }
    )
}
