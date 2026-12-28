/// A saved sign-in. The access token is deliberately absent: it belongs in the Keychain.
public struct Account: Hashable, Codable, Identifiable, Sendable {
    public struct ID: Hashable, Codable, Sendable {
        public let serverID: String
        public let userID: String

        public init(serverID: String, userID: String) {
            self.serverID = serverID
            self.userID = userID
        }
    }

    public let id: ID
    public var server: ServerAddress
    public var username: String
    /// Changes whenever the profile picture does. Nil without a picture.
    public var imageTag: String?

    public init(id: ID, server: ServerAddress, username: String, imageTag: String? = nil) {
        self.id = id
        self.server = server
        self.username = username
        self.imageTag = imageTag
    }
}
