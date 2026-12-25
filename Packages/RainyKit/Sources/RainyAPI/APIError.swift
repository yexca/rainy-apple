import Foundation
import RainyModel

/// Why a request failed. It holds no address and no text of the server, so it can be logged.
public enum APIError: Error, Equatable, Sendable {
    /// The task that waited was canceled.
    case canceled
    /// No answer arrived. The code tells a missing network from a certificate that is not trusted.
    case unreachable(URLError.Code)
    /// The server refused, or a proxy in front of it says that it is away. `retryAfter` is in seconds.
    case server(status: Int, code: ErrorCode, retryAfter: TimeInterval?)
    /// Something answered, but not as Rainy does, such as the sign-in page of a public Wi-Fi.
    case invalidAnswer

    /// The session is over and the user has to sign in again.
    public var isSignedOut: Bool {
        if case .server(status: 401, _, _) = self { true } else { false }
    }

    /// The server does not have what was asked for, or not for this account. Any other error says nothing about it.
    public var isRefusal: Bool {
        switch self {
        case .server(status: 403, _, _), .server(status: 404, _, _): true
        default: false
        }
    }
}

public struct ErrorCode: OpenCode {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let badRequest = ErrorCode(rawValue: "bad_request")
    public static let unauthorized = ErrorCode(rawValue: "unauthorized")
    public static let totpRequired = ErrorCode(rawValue: "totp_required")
    public static let totpInvalid = ErrorCode(rawValue: "totp_invalid")
    public static let forbidden = ErrorCode(rawValue: "forbidden")
    /// A demo server changes nothing.
    public static let demoReadOnly = ErrorCode(rawValue: "demo_read_only")
    public static let notFound = ErrorCode(rawValue: "not_found")
    public static let conflict = ErrorCode(rawValue: "conflict")
    public static let rateLimited = ErrorCode(rawValue: "rate_limited")
    public static let `internal` = ErrorCode(rawValue: "internal")
    public static let notImplemented = ErrorCode(rawValue: "not_implemented")
    public static let unavailable = ErrorCode(rawValue: "unavailable")

    /// For an answer that names no code, such as a proxy's error page. Rainy names one whenever it refuses something,
    /// so a refusal without one says nothing about it: some proxies answer 404 for a container that is down.
    init?(status: Int) {
        switch status {
        case 429: self = .rateLimited
        case 501: self = .notImplemented
        case 502...504: self = .unavailable
        case 500...: self = .internal
        default: return nil
        }
    }
}

extension APIError {
    init(_ error: any Error) {
        self = switch error {
        case let error as APIError: error
        case is CancellationError, URLError.cancelled: .canceled
        case let error as URLError: .unreachable(error.code)
        default: .invalidAnswer
        }
    }

    /// Reads an answer that is not a success.
    init(_ response: HTTPURLResponse, body: Data) {
        struct Body: Decodable {
            struct Details: Decodable { let code: ErrorCode }
            let error: Details
        }
        let status = response.statusCode
        let named = (try? JSONDecoder().decode(Body.self, from: body))?.error.code
        // Rainy never redirects a request to its API.
        guard status >= 400, let code = named ?? ErrorCode(status: status) else {
            self = .invalidAnswer
            return
        }
        self = .server(
            status: status,
            code: code,
            retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap(UInt.init).map(TimeInterval.init)
        )
    }
}
