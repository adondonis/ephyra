import Foundation

/// How this installation identifies itself to a Jellyfin server.
public struct ClientIdentity: Hashable, Sendable {
    public var client: String
    public var device: String
    /// Must stay the same across launches.
    public var deviceID: String
    public var version: String

    public init(client: String, device: String, deviceID: String, version: String) {
        self.client = client
        self.device = device
        self.deviceID = deviceID
        self.version = version
    }

    /// Value for the `Authorization` header. Pass no token before sign-in.
    public func authorizationHeader(token: String? = nil) -> String {
        var fields = [
            ("Client", client),
            ("Device", device),
            ("DeviceId", deviceID),
            ("Version", version),
        ]
        if let token {
            fields.append(("Token", token))
        }
        return "MediaBrowser " + fields
            .map { "\($0)=\"\(Self.percentEncoded($1))\"" }
            .joined(separator: ", ")
    }

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private static func percentEncoded(_ value: String) -> String {
        // Only returns nil for strings that are not valid Unicode, which Swift strings always are.
        value.addingPercentEncoding(withAllowedCharacters: unreserved)!
    }
}
