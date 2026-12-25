import Foundation
import RainyModel

/// A file that is on its way to the device. Its length tells how much of it is there.
public struct PartialFile: Equatable, Sendable {
    public var url: URL
    /// What the server said about the file when the first piece of it came.
    public var version: FileVersion?

    public init(url: URL, version: FileVersion? = nil) {
        self.url = url
        self.version = version
    }
}

public struct FileVersion: Equatable, Sendable {
    /// Tells this version from any other. Nil when the server does not say, or something in front of it changed that:
    /// what broke off then starts over.
    public var etag: String?
    /// Nil when the answer does not say how long the file is.
    public var byteCount: Int64?

    public init(etag: String?, byteCount: Int64?) {
        self.etag = etag
        self.byteCount = byteCount
    }
}

/// Why a file did not arrive. What did stays, and the next try goes on from there.
public enum DownloadError: Error, Equatable, Sendable {
    case request(APIError)
    /// The device has a network, but only one that this download may not use.
    case networkNotAllowed(isLowData: Bool)
    case notWritten(isDiskFull: Bool)
}

extension APIClient {
    /// Downloads a track's original, and goes on where the file ends when the server still has the same one. The server
    /// refuses while `AuthStatus.mayDownload` is false.
    /// - Parameters:
    ///   - size: How long the file should be, for an answer that does not say it.
    ///   - usesCellular: Also allows personal hotspots, and any network in Low Data Mode.
    ///   - onStart: Hears which version comes, before the first piece of it is written. An earlier one is gone from the
    ///     file by then. Returns whether to go on; otherwise the download ends as `canceled`.
    ///   - onProgress: Hears a few times a second how much is there.
    /// - Returns: How long the file is, once it is complete.
    @concurrent
    public func download(
        _ track: Track.ID, to file: PartialFile, size: Int64, usesCellular: Bool,
        onStart: @escaping @Sendable (FileVersion) async -> Bool = { _ in true },
        onProgress: @escaping @Sendable (Int64) -> Void = { _ in }
    ) async throws(DownloadError) -> Int64 {
        do {
            let handle = try Self.open(file.url)
            defer { try? handle.close() }
            var start = Int64(try handle.seekToEnd())
            if start > 0, start == file.version?.byteCount { return start }
            for isLastTry in [false, true] {
                if start > 0, file.version?.etag == nil {
                    try handle.truncate(atOffset: 0)
                    start = 0
                }
                let request = downloadRequest(
                    for: track, from: start, of: file.version?.etag, usesCellular: usesCellular
                )
                let receiver = FileReceiver(
                    handle, from: start, of: file.version, size: size, onStart: onStart, onProgress: onProgress
                )
                do {
                    return try await receiver.receive(request)
                } catch is RangeRefused where !isLastTry {
                    try handle.truncate(atOffset: 0)
                    start = 0
                }
            }
            throw APIError.invalidAnswer
        } catch {
            throw DownloadError(error)
        }
    }

    func downloadRequest(for track: Track.ID, from start: Int64, of etag: String?, usesCellular: Bool) -> URLRequest {
        var request = URLRequest(url: credential.address.url(["download", track.rawValue]), timeoutInterval: 30)
        request.authorize(with: credential.token)
        // A compressed answer has no length and no ranges, and music does not get smaller.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.allowsExpensiveNetworkAccess = usesCellular
        request.allowsConstrainedNetworkAccess = usesCellular
        if start > 0, let etag {
            request.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
            request.setValue(etag, forHTTPHeaderField: "If-Range")
        }
        return request
    }

    private static func open(_ file: URL) throws -> FileHandle {
        do {
            return try FileHandle(forUpdating: file)
        } catch CocoaError.fileNoSuchFile {
            try Data().write(to: file, options: .withoutOverwriting)
            return try FileHandle(forUpdating: file)
        }
    }
}

extension DownloadError {
    init(_ error: any Error) {
        self = switch error {
        case let error as DownloadError: error
        case let error as URLError where error.networkUnavailableReason != nil:
            .networkNotAllowed(isLowData: error.networkUnavailableReason == .constrained)
        case let error as CocoaError: .notWritten(isDiskFull: error.isDiskFull)
        case let error as POSIXError: .notWritten(isDiskFull: error.code == .ENOSPC)
        // It is not the server's: there was nothing to go on with in the first place.
        case is RangeRefused: .request(.invalidAnswer)
        default: .request(APIError(error))
        }
    }
}

extension CocoaError {
    fileprivate var isDiskFull: Bool {
        code == .fileWriteOutOfSpace || (underlying as? POSIXError)?.code == .ENOSPC
    }
}

/// The server does not have the piece that was asked for.
private struct RangeRefused: Error {}

/// Writes the answer to one request into a file, piece by piece as it comes. The next piece is not taken before the
/// last one is written, so a fast network does not fill the memory.
// Safe to share: what changes in here is used on the delegate queue of the session only, which does one thing at a
// time.
private final class FileReceiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let file: FileHandle
    /// How much of the file is there.
    private var count: Int64
    private var version: FileVersion?
    private let size: Int64
    private let onStart: @Sendable (FileVersion) async -> Bool
    private let onProgress: @Sendable (Int64) -> Void

    private var response: HTTPURLResponse?
    /// The beginning of an answer that is no file. It says why.
    private var refusal = Data()
    /// Why the rest is of no use. It goes before what the session says when it was told to stop.
    private var failure: (any Error)?
    private var reportedAt: ContinuousClock.Instant?
    private var completion: CheckedContinuation<Int64, any Error>?
    private var result: Result<Int64, any Error>?

    init(
        _ file: FileHandle, from start: Int64, of version: FileVersion?, size: Int64,
        onStart: @escaping @Sendable (FileVersion) async -> Bool, onProgress: @escaping @Sendable (Int64) -> Void
    ) {
        self.file = file
        count = start
        self.version = version
        self.size = size
        self.onStart = onStart
        self.onProgress = onProgress
    }

    func receive(_ request: URLRequest) async throws -> Int64 {
        let session = HTTP.downloadSession
        let task = session.dataTask(with: request)
        task.delegate = self
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                session.delegateQueue.addOperation {
                    // A task that is canceled before it starts is over at once.
                    if let result = self.result { return continuation.resume(with: result) }
                    self.completion = continuation
                    task.resume()
                }
            }
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: The head

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        do {
            guard let response = response as? HTTPURLResponse else { throw APIError.invalidAnswer }
            self.response = response
            guard 200..<300 ~= response.statusCode else {
                if response.statusCode == 416, count > 0 { throw RangeRefused() }
                return completionHandler(.allow)
            }
            let version = try begin(response)
            self.version = version
            Task { [onStart] in
                let goesOn = await onStart(version)
                session.delegateQueue.addOperation {
                    if !goesOn { self.failure = CancellationError() }
                    completionHandler(goesOn ? .allow : .cancel)
                }
            }
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    /// Makes the file ready for what comes.
    private func begin(_ response: HTTPURLResponse) throws -> FileVersion {
        // Every file of Rainy is an attachment. A page of something in front of it is not.
        guard response.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true
        else { throw APIError.invalidAnswer }
        let etag = response.value(forHTTPHeaderField: "ETag").flatMap { $0.hasPrefix("\"") ? $0 : nil }
        switch response.statusCode {
        case 200:
            // The whole file: this is the first try, or the server has another version by now.
            try file.truncate(atOffset: 0)
            count = 0
            let length = response.expectedContentLength
            return FileVersion(etag: etag, byteCount: length >= 0 ? length : nil)
        case 206:
            guard count > 0, let range = ContentRange(response), range.start == count,
                  etag == nil || etag == version?.etag
            else { throw count > 0 ? RangeRefused() as any Error : APIError.invalidAnswer }
            return FileVersion(etag: version?.etag, byteCount: range.total)
        default:
            throw APIError.invalidAnswer
        }
    }

    // MARK: The body

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        guard response.map({ 200..<300 ~= $0.statusCode }) == true else {
            refusal += data
            // Far more than Rainy's reason. What something else sends might never end.
            if refusal.count > 4096 { dataTask.cancel() }
            return
        }
        do {
            try file.write(contentsOf: data)
            count += Int64(data.count)
            if let length = version?.byteCount, count > length { throw APIError.invalidAnswer }
        } catch {
            failure = error
            dataTask.cancel()
            return
        }
        if let reportedAt, reportedAt.duration(to: .now) < .milliseconds(250) { return }
        reportedAt = .now
        onProgress(count)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let result = Result { try end(with: error) }
        self.result = result
        completion?.resume(with: result)
        completion = nil
    }

    private func end(with error: (any Error)?) throws -> Int64 {
        if let failure { throw failure }
        if let response, !(200..<300 ~= response.statusCode) { throw APIError(response, body: refusal) }
        if let error { throw error }
        // The connection can end early without an error. Without any length, nobody knows whether it did.
        if let length = version?.byteCount {
            guard count == length else { throw URLError(.networkConnectionLost) }
        } else {
            guard count == size, size > 0 else { throw APIError.invalidAnswer }
        }
        return count
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}

/// `Content-Range: bytes 100-199/200`
private struct ContentRange {
    let start: Int64
    let total: Int64

    init?(_ response: HTTPURLResponse) {
        guard let value = response.value(forHTTPHeaderField: "Content-Range"),
              let match = value.wholeMatch(of: /bytes (\d+)-\d+\/(\d+)/),
              let start = Int64(match.1), let total = Int64(match.2)
        else { return nil }
        self.start = start
        self.total = total
    }
}
