import Foundation

/// The base URL of a Jellyfin server: always HTTPS, any base path kept, no trailing slash.
public struct ServerAddress: Hashable, Sendable {
    public enum ParseError: Error, Equatable {
        case invalid
        case notHTTPS
    }

    public let url: URL

    /// Parses what a person types. A bare domain gets `https://`.
    public init(_ input: String) throws(ParseError) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let absolute = trimmed.contains("://") ? trimmed : "https://" + trimmed

        guard var components = URLComponents(string: absolute),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil
        else { throw .invalid }
        guard scheme == "https" else { throw .notHTTPS }

        components.scheme = scheme
        components.host = host.lowercased()
        while components.path.hasSuffix("/") {
            components.path.removeLast()
        }

        guard let url = components.url else { throw .invalid }
        self.url = url
    }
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
