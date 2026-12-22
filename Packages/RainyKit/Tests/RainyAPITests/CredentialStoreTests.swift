import Foundation
@testable import RainyAPI
import Security
import Synchronization
import Testing

/// Uses a stand-in for the Keychain: a test process may not use the real one.
struct CredentialStoreTests {
    @Test func accountsAreKeptApart() throws {
        let store = FakeKeychain().store()
        let (home, work) = (try account("a.example"), try account("b.example"))
        #expect(try store.credentials().isEmpty)

        try store.save(home)
        try store.save(work)
        #expect(try Set(store.credentials()) == [home, work])

        try store.remove(home.id)
        #expect(try store.credentials() == [work])
    }

    @Test func savingAgainReplacesTheAccount() throws {
        let store = FakeKeychain().store()
        let old = try account("a.example")
        let new = Credential(id: old.id, address: old.address, userId: "u1", username: "new", token: SessionToken("2"))
        try store.save(old)
        try store.save(new)
        #expect(try store.credentials() == [new])
    }

    @Test func removingAnUnknownAccountSucceeds() throws {
        try FakeKeychain().store().remove(UUID())
    }

    @Test func itemsStayOnThisDevice() throws {
        let keychain = FakeKeychain()
        let store = keychain.store(accessGroup: "group")
        let account = try account("a.example")
        try store.save(account)
        try store.save(account)
        _ = try store.credentials()
        try store.remove(account.id)

        let calls = keychain.calls
        #expect(calls.map(\.function) == ["add", "add", "update", "copy", "copy", "delete"])
        for call in calls {
            #expect(call.attributes[kSecClass as String] == kSecClassGenericPassword as String)
            #expect(call.attributes[kSecAttrService as String] == "test")
            #expect(call.attributes[kSecAttrAccessGroup as String] == "group")
            #expect(call.attributes[kSecAttrSynchronizable as String] == "false")
            #expect(call.attributes[kSecUseDataProtectionKeychain as String] == "true")
        }
        for call in calls where ["add", "update"].contains(call.function) {
            #expect(call.attributes[kSecAttrAccessible as String]
                == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        }
    }

    @Test func withoutAGroupNoneIsNamed() throws {
        let keychain = FakeKeychain()
        _ = try keychain.store().credentials()
        #expect(try #require(keychain.calls.first).attributes[kSecAttrAccessGroup as String] == nil)
    }

    @Test func anUnreadableItemDoesNotHideTheOthers() throws {
        let keychain = FakeKeychain()
        let account = try account("a.example")
        try keychain.store().save(account)
        keychain.put(Data("from another version".utf8), as: "broken")
        #expect(try keychain.store().credentials() == [account])
    }

    @Test(arguments: [
        (errSecInteractionNotAllowed, CredentialStoreError.locked),
        (errSecMissingEntitlement, .failed(errSecMissingEntitlement)),
    ])
    func refusals(status: OSStatus, error: CredentialStoreError) throws {
        let store = FakeKeychain(refusing: status).store()
        let account = try account("a.example")
        #expect(throws: error) { try store.credentials() }
        #expect(throws: error) { try store.save(account) }
        #expect(throws: error) { try store.remove(account.id) }
    }

    private func account(_ host: String) throws -> Credential { try credential(at: URL(string: "https://\(host)")!) }
}

/// Keeps items by account name and answers like the `SecItem` functions.
private final class FakeKeychain: Sendable {
    struct Call: Sendable {
        let function: String
        /// Without the secret data.
        let attributes: [String: String]
    }

    private let items = Mutex<[String: Data]>([:])
    private let log = Mutex<[Call]>([])
    private let refusal: OSStatus?

    init(refusing refusal: OSStatus? = nil) { self.refusal = refusal }

    var calls: [Call] { log.withLock { $0 } }

    func put(_ data: Data, as account: String) { items.withLock { $0[account] = data } }

    func store(accessGroup: String? = nil) -> KeychainCredentialStore {
        KeychainCredentialStore(service: "test", accessGroup: accessGroup, keychain: Keychain(
            add: { self.record("add", $0) ?? self.add($0) },
            copy: { query in self.record("copy", query).map { ($0, nil) } ?? self.copy(query) },
            update: { self.record("update", $0.merging($1) { $1 }) ?? self.update($0, $1) },
            delete: { self.record("delete", $0) ?? self.delete($0) }
        ))
    }

    private func record(_ function: String, _ attributes: [CFString: Any]) -> OSStatus? {
        let texts = attributes.filter { $0.key != kSecValueData }.map { ($0.key as String, "\($0.value)") }
        let call = Call(function: function, attributes: Dictionary(uniqueKeysWithValues: texts))
        log.withLock { $0.append(call) }
        return refusal
    }

    private func add(_ item: [CFString: Any]) -> OSStatus {
        guard let account = item[kSecAttrAccount] as? String, let data = item[kSecValueData] as? Data else {
            return errSecParam
        }
        return items.withLock { items in
            guard items[account] == nil else { return errSecDuplicateItem }
            items[account] = data
            return errSecSuccess
        }
    }

    private func copy(_ query: [CFString: Any]) -> (OSStatus, Any?) {
        let items = items.withLock { $0 }
        if let account = query[kSecAttrAccount] as? String {
            return items[account].map { (errSecSuccess, $0 as CFData) } ?? (errSecItemNotFound, nil)
        }
        // Like the real one, it refuses to return the data of several items.
        guard query[kSecReturnData] == nil else { return (errSecParam, nil) }
        if items.isEmpty { return (errSecItemNotFound, nil) }
        return (errSecSuccess, items.keys.map { [kSecAttrAccount: $0] } as CFArray)
    }

    private func update(_ query: [CFString: Any], _ content: [CFString: Any]) -> OSStatus {
        guard let account = query[kSecAttrAccount] as? String, let data = content[kSecValueData] as? Data else {
            return errSecParam
        }
        return items.withLock { $0.updateValue(data, forKey: account) } == nil ? errSecItemNotFound : errSecSuccess
    }

    private func delete(_ query: [CFString: Any]) -> OSStatus {
        guard let account = query[kSecAttrAccount] as? String else { return errSecParam }
        return items.withLock { $0.removeValue(forKey: account) } == nil ? errSecItemNotFound : errSecSuccess
    }
}
