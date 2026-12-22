import AVFoundation
import RainyPlayer

extension EngineFailure {
    /// Tells apart what AVFoundation reports for an item that failed.
    init(_ error: (any Error)?) {
        guard let error = error as NSError? else { self = .unreachable; return }
        switch (error.domain, error.code) {
        case (NSURLErrorDomain, NSURLErrorUserAuthenticationRequired): self = .unauthorized
        case (NSURLErrorDomain, NSURLErrorNoPermissionsToReadFile): self = .forbidden
        case (NSURLErrorDomain, NSURLErrorFileDoesNotExist): self = .missing
        // Any 5xx answer has the same code. A proxy sends 502 or 504 for a server that is down.
        case (NSURLErrorDomain, NSURLErrorResourceUnavailable):
            let answer = error.userInfo[NSUnderlyingErrorKey] as? NSError
            self = answer?.code == Self.serviceUnavailable ? .busy : .unreachable
        #if !os(macOS)
        case (AVFoundationErrorDomain, AVError.mediaServicesWereReset.rawValue): self = .unreachable
        #endif
        case (AVFoundationErrorDomain, _): self = .undecodable
        default: self = .unreachable
        }
    }

    /// The `OSStatus` that stands for a 503.
    private static let serviceUnavailable = -16849
}
