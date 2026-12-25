import Foundation
import Network

/// Where a Rainy server is: scheme, host, and port. The server is always at the root, so there is no path.
public struct ServerAddress: Hashable, Sendable {
    public let url: URL

    public var isEncrypted: Bool { url.scheme == "https" }

    /// Reads an address the user typed.
    public init(_ text: String) throws(ServerAddressError) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if IPv6Address(text) != nil { text = "[\(text)]" }
        let hasScheme = text.contains("://")
        guard var parts = URLComponents(string: hasScheme ? text : "https://" + text),
              let host = parts.encodedHost?.lowercased(),
              parts.user == nil, parts.password == nil
        else { throw .invalid }
        guard ["", "/"].contains(parts.path), parts.query == nil, parts.fragment == nil else { throw .hasPath }

        if !hasScheme, Self.isLocal(host) {
            parts.scheme = "http"
            parts.port = parts.port ?? 7650
        }
        guard let address = Self(scheme: parts.scheme, host: host, port: parts.port) else { throw .invalid }
        self = address
    }

    /// The server that a URL belongs to.
    init?(of url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        self.init(scheme: parts.scheme, host: parts.encodedHost?.lowercased(), port: parts.port)
    }

    private init?(scheme: String?, host: String?, port: Int?) {
        let defaultPorts = ["http": 80, "https": 443]
        guard let scheme = scheme?.lowercased(), let defaultPort = defaultPorts[scheme], let host, !host.isEmpty,
              (1...65_535).contains(port ?? defaultPort)
        else { return nil }
        let suffix = if let port, port != defaultPort { ":\(port)" } else { "" }
        guard let url = URL(string: "\(scheme)://\(host)\(suffix)") else { return nil }
        self.url = url
    }

    /// Whether a host is on the user's own network, where servers rarely have a certificate.
    private static func isLocal(_ host: String) -> Bool {
        !host.contains(".") || host.hasPrefix("[") || host.hasSuffix(".local") || IPv4Address(host) != nil
    }

    /// The URL of an API route. Pairs without a value are left out of the query.
    func url(_ path: [String], query: KeyValuePairs<String, String?> = [:]) -> URL {
        // Always a URL: everything after the origin is encoded.
        URL(string: "\(url.absoluteString)/api/\(Self.route(path, query: query))")!
    }

    /// What follows the address and `/api/`.
    static func route(_ path: [String], query: KeyValuePairs<String, String?>) -> String {
        let path = path.map(\.urlEncoded).joined(separator: "/")
        let query = query
            .compactMap { name, value in value.map { "\(name)=\($0.urlEncoded)" } }
            .joined(separator: "&")
        return query.isEmpty ? path : "\(path)?\(query)"
    }
}

public enum ServerAddressError: Error, Equatable, Sendable {
    /// Not an `http` or `https` address.
    case invalid
    /// Something follows the host. Rainy does not run below a path.
    case hasPath
}

extension ServerAddress: Codable {
    public init(from decoder: any Decoder) throws {
        try self.init(decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(url.absoluteString)
    }
}

extension String {
    /// Encoded as one path segment or query value. `URLQueryItem` leaves `+` as it is, which the server reads as a
    /// space.
    fileprivate var urlEncoded: String {
        addingPercentEncoding(withAllowedCharacters: .unreserved) ?? ""
    }
}

extension CharacterSet {
    fileprivate static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )
}
