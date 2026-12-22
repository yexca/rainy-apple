import Foundation
import RainyModel

/// A server that is ready to sign in to.
public struct RainyServer: Sendable {
    /// Where the server answered, which can differ from the address that was asked, such as `https` for `http`.
    public let address: ServerAddress
    public let version: String
    /// The account everybody uses on a demo server; nil on any other.
    public let demoUser: User?

    /// Checks that a Rainy server the app can work with answers at an address.
    public static func find(at address: ServerAddress) async throws(SignInError) -> RainyServer {
        let endpoint = Endpoint<AuthStatus>.status
        let status: AuthStatus, final: ServerAddress
        do {
            let request = try endpoint.request(to: address, token: nil)
            let (data, response) = try await HTTP.answer(to: request, within: .seconds(15), redirects: .onHost)
            // A redirect to another path leads to a sign-in page or to a server below a path.
            guard let url = response.url, url.path() == request.url?.path(), let origin = ServerAddress(of: url)
            else { throw APIError.invalidAnswer }
            (status, final) = (try endpoint.decode(data), origin)
        } catch {
            switch APIError(error) {
            case .invalidAnswer, .server(status: ..<500, _, _): throw .notRainy
            case let error: throw .failed(error)
            }
        }
        guard !status.version.isEmpty else { throw .notRainy }
        guard isSupported(status.version) else { throw .outdated(version: status.version) }
        guard status.initialized else { throw .notSetUp }
        return RainyServer(address: final, version: status.version, demoUser: status.demo ? status.user : nil)
    }

    /// Signs in.
    /// - Parameters:
    ///   - code: The two-factor code, for an account that needs one.
    ///   - id: The id of the credential that this one replaces, to sign in again to the same account.
    public func signIn(
        username: String,
        password: String,
        code: String? = nil,
        id: Credential.ID = UUID()
    ) async throws(SignInError) -> Credential {
        let endpoint = Endpoint<User>(
            "auth", "login", method: .post, body: Login(username: username, password: password, code: code)
        )
        do {
            let request = try endpoint.request(to: address, token: nil)
            let (data, response) = try await HTTP.answer(to: request)
            let user = try endpoint.decode(data)
            let headers = response.allHeaderFields as? [String: String] ?? [:]
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: address.url)
            guard let cookie = cookies.first(where: { $0.name == sessionCookieName }) else {
                throw APIError.invalidAnswer
            }
            let token = SessionToken(cookie.value)
            return Credential(id: id, address: address, userId: user.id, username: user.username, token: token)
        } catch {
            throw SignInError(APIError(error))
        }
    }

    /// The credential of a demo server's account, which needs no sign-in; nil on any other server.
    public func demoCredential(id: Credential.ID = UUID()) -> Credential? {
        demoUser.map { Credential(id: id, address: address, userId: $0.id, username: $0.username, token: nil) }
    }

    /// v0.4.4 or later. A local build calls itself `dev`.
    static func isSupported(_ version: String) -> Bool {
        if version == "dev" { return true }
        let numbers = version.trimmingPrefix("v").prefix { $0.isNumber || $0 == "." }
            .split(separator: ".").compactMap { Int($0) }
        return !numbers.lexicographicallyPrecedes([0, 4, 4])
    }
}

/// Why a server cannot be used, or refused to sign in.
public enum SignInError: Error, Equatable, Sendable {
    /// Something else answers at this address.
    case notRainy
    /// The server is older than the app supports.
    case outdated(version: String)
    /// The server has no account yet. Its web app makes the first one.
    case notSetUp
    case wrongCredentials
    /// The password is right, and the account also needs a two-factor code.
    case codeRequired
    case wrongCode
    /// `retryAfter` is in seconds; nil when the server does not say.
    case tooManyAttempts(retryAfter: TimeInterval?)
    /// Anything else, above all `.unreachable`.
    case failed(APIError)

    fileprivate init(_ error: APIError) {
        self = switch error {
        case .server(_, .totpRequired, _): .codeRequired
        case .server(_, .totpInvalid, _): .wrongCode
        case .server(status: 401, _, _): .wrongCredentials
        case .server(status: 429, _, let retryAfter): .tooManyAttempts(retryAfter: retryAfter)
        default: .failed(error)
        }
    }
}

let sessionCookieName = "rainy_session"

private struct Login: Encodable {
    let username: String
    let password: String
    let code: String?
}
