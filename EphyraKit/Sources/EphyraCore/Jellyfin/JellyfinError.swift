/// Failures reported by the server. Connection problems surface as `URLError` instead.
public enum JellyfinError: Error, Equatable {
    /// Wrong credentials, or a token that is no longer valid.
    case unauthorized
    /// The Quick Connect code expired or was never issued.
    case quickConnectExpired
    /// The address answered, but not like a Jellyfin server.
    case notJellyfin
    case unsupportedVersion(String)
    case http(status: Int)
    case unexpectedResponse
}
