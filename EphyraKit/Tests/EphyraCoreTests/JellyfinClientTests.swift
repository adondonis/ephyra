@testable import EphyraCore
import Foundation
import Testing

struct JellyfinClientTests {
    @Test(arguments: [
        ("12.0.0", true), ("12.2.0", true), ("13.0", true),
        ("10.11.6", false), ("", false), ("unknown", false),
    ])
    func supportsVersion12AndLater(version: String, expected: Bool) {
        #expect(JellyfinClient.isSupported(version: version) == expected)
    }

    @Test func imageURLKeepsBasePathAndHoldsNoToken() throws {
        let session = JellyfinSession(
            account: Account(
                id: .init(serverID: "s", userID: "u"),
                server: try ServerAddress("example.com/jellyfin"),
                username: "listener"
            ),
            token: "secret-token",
            identity: ClientIdentity(client: "Ephyra", device: "iPhone", deviceID: "d", version: "1")
        )
        let artwork = Artwork(itemID: ItemID(serverID: "s", itemID: "abc"), tag: "t1")
        #expect(
            session.artworkURL(for: artwork, pixels: 300).absoluteString
                == "https://example.com/jellyfin/Items/abc/Images/Primary?fillHeight=300&fillWidth=300&quality=90&tag=t1"
        )
    }
}
