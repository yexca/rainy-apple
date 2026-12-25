import Foundation
import Observation
import RainyAPI

/// Why signing in did not work.
public enum SignInProblem: Error, Equatable, Sendable {
    case address(ServerAddressError)
    case refused(SignInError)
    /// The server agreed, and the account could not be kept on this device.
    case notKept(CredentialStoreError)
}

/// Signing in: the server, then the account, then the two-factor code where one is needed.
@MainActor @Observable
public final class SignInModel {
    public enum Step: Hashable, Sendable { case address, password, code }

    public var address = ""
    public var username = ""
    public var password = ""
    public var code = ""

    public private(set) var step: Step
    public private(set) var problem: SignInProblem?
    public private(set) var isWorking = false
    /// Where the password goes.
    public private(set) var server: ServerAddress?

    /// The account whose session is over. Its server and username stay.
    public let renewed: Credential?

    @ObservationIgnored private var found: RainyServer?
    /// Returns false when the listener would rather keep the account that is here.
    @ObservationIgnored private let finish: @MainActor (Credential) async throws(CredentialStoreError) -> Bool

    /// - Parameter credential: Signs in again to this account.
    public convenience init(for app: AppModel, again credential: Credential? = nil) {
        self.init(again: credential) { [weak app] credential async throws(CredentialStoreError) in
            try await app?.signIn(credential) ?? false
        }
    }

    init(
        again credential: Credential? = nil,
        finish: @escaping @MainActor (Credential) async throws(CredentialStoreError) -> Bool
    ) {
        renewed = credential
        server = credential?.address
        username = credential?.username ?? ""
        step = credential == nil ? .address : .password
        self.finish = finish
    }

    public var canSubmit: Bool {
        switch step {
        case .address: !address.trimmingCharacters(in: .whitespaces).isEmpty
        case .password: !username.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
        case .code: !code.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    public func submit() async {
        guard canSubmit, !isWorking else { return }
        isWorking = true
        problem = nil
        defer { isWorking = false }
        do {
            switch step {
            case .address: try await findServer()
            case .password: try await signIn(code: nil)
            case .code: try await signIn(code: code.filter { !$0.isWhitespace })
            }
        } catch .refused(.codeRequired) {
            step = .code
        } catch .refused(.failed(.canceled)) {
            // The listener went away.
        } catch {
            if error == .refused(.wrongCode) { code = "" }
            if error == .refused(.wrongCredentials) { step = .password }
            problem = error
        }
    }

    /// Back to the server's address, or from the code to the password. Not while an answer is on its way, which would
    /// belong to the step that was left.
    public func goBack() {
        guard !isWorking else { return }
        problem = nil
        code = ""
        if step == .code {
            step = .password
        } else if renewed == nil {
            step = .address
            password = ""
            (found, server) = (nil, nil)
        }
    }

    private func findServer() async throws(SignInProblem) {
        let address: ServerAddress
        do { address = try ServerAddress(self.address) } catch { throw .address(error) }
        let found = try await find(address)
        if let credential = found.demoCredential() { return try await keep(credential) }
        (self.found, server, step) = (found, found.address, .password)
    }

    private func signIn(code: String?) async throws(SignInProblem) {
        guard let server else { return }
        // Signing in again starts here, and the server may have been updated in the meantime.
        let found = if let found { found } else { try await find(server) }
        self.found = found
        let credential: Credential
        do {
            credential = try await found.signIn(
                username: username.trimmingCharacters(in: .whitespaces), password: password, code: code,
                id: renewed?.id ?? UUID()
            )
        } catch {
            throw .refused(error)
        }
        try await keep(credential)
    }

    private func find(_ address: ServerAddress) async throws(SignInProblem) -> RainyServer {
        do { return try await RainyServer.find(at: address) } catch { throw .refused(error) }
    }

    private func keep(_ credential: Credential) async throws(SignInProblem) {
        let isKept: Bool
        do { isKept = try await finish(credential) } catch { throw .notKept(error) }
        (password, code) = ("", "")
        // The code went with the password.
        if !isKept, step == .code { step = .password }
    }
}
