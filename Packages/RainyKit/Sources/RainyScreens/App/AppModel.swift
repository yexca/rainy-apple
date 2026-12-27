import Foundation
import Observation
import RainyAPI
import RainyKit
import RainyPlayer

/// Whether somebody is signed in, from the app's start to its end.
@MainActor @Observable
public final class AppModel {
    typealias MakeSession = @MainActor (
        Credential, PlayerSettings, _ usesCellular: Bool, @escaping AccountSession.Placeholder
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
    public var downloads: DownloadSettings {
        didSet {
            settings.downloads = downloads
            account?.session.downloads.usesCellular = downloads.usesCellular
        }
    }

    /// Whether the listener has to say what becomes of the account that is here: they signed in as somebody else.
    public var isAskingToReplace = false
    /// What they would lose. It stays when the question closes, which still shows it meanwhile.
    public private(set) var replacementLoss: AccountLoss?
    @ObservationIgnored private var replacement: CheckedContinuation<Bool, Never>?

    public var account: Account? {
        if case .signedIn(let account) = stage { account } else { nil }
    }

    @ObservationIgnored private let credentials: any CredentialStore
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let makeSession: MakeSession
    /// Gives a picture of the mascot, which only the app has.
    @ObservationIgnored private let picture: @MainActor (PlaceholderArt) -> AccountSession.Picture?
    /// nil where the system has no such task.
    @ObservationIgnored private let continued: ContinuedDownloads?
    @ObservationIgnored private var isInFront = false {
        didSet { continued?.isInFront = isInFront }
    }
    @ObservationIgnored private var savingSettings: Task<Void, Never>?
    /// The last time the listener signed out. It may still be going on.
    @ObservationIgnored private var signingOut: Task<Void, Never>?

    /// - Parameters:
    ///   - service: Names the app's items in the Keychain.
    ///   - continuedTask: Lets downloads go on in the background, on a system that has something for it.
    ///   - picture: Gives a picture of the mascot for the lock screen.
    public convenience init(
        service: String, continuedTask: (any ContinuedTask)? = nil,
        picture: @escaping @MainActor (PlaceholderArt) -> AccountSession.Picture?
    ) {
        Task { await AccountSession.finishRemovals() }
        let credentials = KeychainCredentialStore(service: service)
        self.init(credentials: credentials, defaults: .standard, continuedTask: continuedTask, picture: picture) {
            AccountSession($0, in: credentials, settings: $1, usesCellular: $2, placeholder: $3)
        }
    }

    init(
        credentials: any CredentialStore,
        defaults: UserDefaults,
        continuedTask: (any ContinuedTask)? = nil,
        picture: @escaping @MainActor (PlaceholderArt) -> AccountSession.Picture? = { _ in nil },
        makeSession: @escaping MakeSession
    ) {
        self.credentials = credentials
        settings = SettingsStore(defaults)
        look = settings.look
        mascot = settings.mascot
        downloads = settings.downloads
        self.picture = picture
        self.makeSession = makeSession
        continued = continuedTask.map { ContinuedDownloads($0) }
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
    public func quit() async {
        continued?.end()
        await signingOut?.value
        await account?.session.close()
    }

    // MARK: Signing in and out

    /// Keeps the account and changes to it. Signing in again to the same account finds it as it was.
    /// - Returns: False when the listener would rather keep the account that is here. It still needs its password.
    @discardableResult
    public func signIn(_ credential: Credential) async throws(CredentialStoreError) -> Bool {
        // It would take away the directory of the same account.
        await signingOut?.value
        let known = account?.credential
        if let account, let known, known.id == credential.id, known.userId != credential.userId {
            // The server was set up anew. What this device keeps for the old account is not for this one.
            guard await mayReplace(account) else {
                await end(credential)
                return false
            }
            return try await signIn(credential.withNewID())
        }
        do {
            try credentials.save(credential)
        } catch {
            await end(credential)
            throw error
        }
        storeError = nil
        continued?.end()
        if let account, known?.id == credential.id {
            await account.session.close()
            account.change(to: session(for: credential))
        } else {
            _ = try? await account?.signOut()
            open(credential)
        }
        return true
    }

    /// Nobody can use this session, so it should not stay open on the server.
    private func end(_ credential: Credential) async {
        _ = try? await APIClient(credential).send(.logout, within: .seconds(5))
    }

    private func mayReplace(_ account: Account) async -> Bool {
        let loss = account.loss
        guard !loss.isNothing else { return true }
        // Another window may still ask the same.
        answerReplacement(false)
        return await withCheckedContinuation {
            replacement = $0
            replacementLoss = loss
            isAskingToReplace = true
        }
    }

    /// The listener's answer. Signing in goes on with it.
    public func answerReplacement(_ isWanted: Bool) {
        isAskingToReplace = false
        replacement?.resume(returning: isWanted)
        replacement = nil
    }

    public func signOut() async {
        guard let account, !account.isSigningOut else { return }
        account.isSigningOut = true
        answerReplacement(false)
        let task = Task { await leave(account) }
        signingOut = task
        await task.value
    }

    private func leave(_ account: Account) async {
        defer { account.isSigningOut = false }
        // Also when the account stays after all: its downloads go on without the task.
        continued?.end()
        do {
            try await account.signOut()
            savingSettings?.cancel()
            stage = .signedOut
        } catch {
            account.say(.notSignedOut(error))
        }
    }

    private func open(_ credential: Credential) {
        let account = Account(session(for: credential))
        account.onDownloadRequest = { [weak account, continued] in
            if let account { continued?.request(for: account) }
        }
        stage = .signedIn(account)
    }

    private func session(for credential: Credential) -> AccountSession {
        let session = makeSession(credential, settings.settings, downloads.usesCellular) { [weak self] in
            self?.placeholder(for: $0)
        }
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
