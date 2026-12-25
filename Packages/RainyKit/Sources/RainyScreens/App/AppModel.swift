import Foundation
import Observation
import RainyAPI
import RainyKit
import RainyPlayer

/// Whether somebody is signed in, from the app's start to its end.
@MainActor @Observable
public final class AppModel {
    typealias MakeSession = @MainActor (
        Credential, PlayerSettings, @escaping AccountSession.Placeholder
    ) -> AccountSession

    public enum Stage {
        /// The accounts were not read yet.
        case starting
        /// The device was not unlocked since it started. The accounts are there, and `start()` finds them later.
        case locked
        case signedOut
        case signedIn(Account)
    }

    public private(set) var stage = Stage.starting
    /// Why the stored accounts could not be read, when it is not that the device is locked.
    public private(set) var storeError: CredentialStoreError?
    public var look: LookSettings {
        didSet { settings.look = look }
    }
    /// Where the mascot is. Also for the pages without an account.
    public var mascot: MascotSettings {
        didSet {
            settings.mascot = mascot
            account?.session.placeholdersChanged()
        }
    }

    public var account: Account? {
        if case .signedIn(let account) = stage { account } else { nil }
    }

    @ObservationIgnored private let credentials: any CredentialStore
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let makeSession: MakeSession
    /// Gives a picture of the mascot, which only the app has.
    @ObservationIgnored private let picture: @MainActor (PlaceholderArt) -> AccountSession.Picture?
    @ObservationIgnored private var isInFront = false
    @ObservationIgnored private var savingSettings: Task<Void, Never>?

    /// - Parameters:
    ///   - service: Names the app's items in the Keychain.
    ///   - picture: Gives a picture of the mascot for the lock screen.
    public convenience init(
        service: String, picture: @escaping @MainActor (PlaceholderArt) -> AccountSession.Picture?
    ) {
        Task { await AccountSession.finishRemovals() }
        let credentials = KeychainCredentialStore(service: service)
        self.init(credentials: credentials, defaults: .standard, picture: picture) {
            AccountSession($0, in: credentials, settings: $1, placeholder: $2)
        }
    }

    init(
        credentials: any CredentialStore,
        defaults: UserDefaults,
        picture: @escaping @MainActor (PlaceholderArt) -> AccountSession.Picture? = { _ in nil },
        makeSession: @escaping MakeSession
    ) {
        self.credentials = credentials
        settings = SettingsStore(defaults)
        look = settings.look
        mascot = settings.mascot
        self.picture = picture
        self.makeSession = makeSession
    }

    // MARK: The app's life

    /// Finds the account from last time.
    public func start() {
        switch stage {
        case .starting, .locked: break
        case .signedOut, .signedIn: return
        }
        do {
            guard let credential = try credentials.credentials().first else {
                stage = .signedOut
                return
            }
            open(credential)
        } catch .locked {
            stage = .locked
        } catch {
            storeError = error
            stage = .signedOut
        }
    }

    public func enterForeground() {
        isInFront = true
        start()
        account?.session.enterForeground()
    }

    /// Returns when everything is saved.
    public func enterBackground() async {
        isInFront = false
        await account?.session.enterBackground()
    }

    /// The app is about to end. Returns when everything is saved.
    public func quit() async { await account?.session.close() }

    // MARK: Signing in and out

    /// Keeps the account and changes to it. Signing in again to the same account finds it as it was.
    public func signIn(_ credential: Credential) async throws(CredentialStoreError) {
        let known = account?.credential
        if let known, known.id == credential.id, known.userId != credential.userId {
            // The server was set up anew. What this device keeps for the old account is not for this one.
            return try await signIn(credential.withNewID())
        }
        do {
            try credentials.save(credential)
        } catch {
            // Nobody can use this session, so it should not stay open on the server.
            _ = try? await APIClient(credential).send(.logout, within: .seconds(5))
            throw error
        }
        storeError = nil
        if let account, known?.id == credential.id {
            await account.session.close()
            account.change(to: session(for: credential))
        } else {
            _ = try? await account?.signOut()
            open(credential)
        }
    }

    public func signOut() async {
        guard let account, !account.isSigningOut else { return }
        account.isSigningOut = true
        defer { account.isSigningOut = false }
        do {
            try await account.signOut()
            savingSettings?.cancel()
            stage = .signedOut
        } catch {
            account.say(.notSignedOut(error))
        }
    }

    private func open(_ credential: Credential) {
        stage = .signedIn(Account(session(for: credential)))
    }

    private func session(for credential: Credential) -> AccountSession {
        let session = makeSession(credential, settings.settings) { [weak self] in self?.placeholder(for: $0) }
        savingSettings?.cancel()
        savingSettings = Task { [settings, player = session.player] in
            for await new in Observations({ player.settings }) { settings.settings = new }
        }
        if isInFront { session.enterForeground() }
        return session
    }

    /// The lock screen has the same picture as the player.
    private func placeholder(for entry: QueueEntry) -> AccountSession.Picture? {
        mascot.showsIllustrations ? picture(entry.placeholder) : nil
    }
}

private extension Credential {
    func withNewID() -> Credential {
        Credential(id: UUID(), address: address, userId: userId, username: username, token: token)
    }
}
