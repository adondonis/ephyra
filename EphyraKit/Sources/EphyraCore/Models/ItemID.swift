/// Identifies an album, track or playlist across servers, so saved data never collides.
public struct ItemID: Hashable, Codable, Sendable {
    public let serverID: String
    public let itemID: String

    public init(serverID: String, itemID: String) {
        self.serverID = serverID
        self.itemID = itemID
    }
}
