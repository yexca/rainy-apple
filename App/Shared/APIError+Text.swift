import Foundation
import RainyAPI

extension APIError {
    /// Whether the server did not answer, as opposed to an answer that says no.
    var isConnection: Bool {
        switch self {
        case .unreachable, .invalidAnswer: true
        case .server(_, let code, _): code == .unavailable
        case .canceled: false
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .unreachable(.notConnectedToInternet), .unreachable(.dataNotAllowed): "You’re Offline"
        case .unreachable, .invalidAnswer: "Server Unreachable"
        case .server(_, .notFound, _): "No Longer in the Library"
        case .server, .canceled: "Something Went Wrong"
        }
    }

    var message: LocalizedStringResource {
        switch self {
        case .unreachable(let code): Self.message(for: code)
        case .invalidAnswer: "Can’t reach the Rainy server. Check your connection and try again."
        case .server(_, let code, _): Self.message(for: code)
        case .canceled: "An unexpected error occurred."
        }
    }

    private static func message(for code: URLError.Code) -> LocalizedStringResource {
        switch code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: "There is no network connection."
        case .appTransportSecurityRequiresSecureConnection: "This address needs https."
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid, .secureConnectionFailed:
            "This device doesn’t trust the server’s certificate."
        default: "Can’t reach the Rainy server right now. It may be starting up or offline."
        }
    }

    private static func message(for code: ErrorCode) -> LocalizedStringResource {
        switch code {
        case .unauthorized: "Your session has expired. Please sign in again."
        case .forbidden: "You don’t have permission to do that."
        case .demoReadOnly: "This is a read-only demo, so changes aren’t saved."
        case .notFound: "It was removed or can’t be found any more."
        case .rateLimited: "Too many attempts. Please wait a few minutes and try again."
        case .internal: "The server ran into a problem. Please try again."
        case .notImplemented: "This isn’t supported yet."
        case .unavailable: "The server is temporarily unavailable. Please try again shortly."
        default: "An unexpected error occurred."
        }
    }
}
