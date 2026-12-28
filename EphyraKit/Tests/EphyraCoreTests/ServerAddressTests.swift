import EphyraCore
import Foundation
import Testing

struct ServerAddressTests {
    @Test(arguments: [
        ("music.example.com", "https://music.example.com"),
        ("  music.example.com/ \n", "https://music.example.com"),
        ("HTTPS://Music.Example.com", "https://music.example.com"),
        ("music.example.com:8920", "https://music.example.com:8920"),
        ("https://example.com/jellyfin/", "https://example.com/jellyfin"),
        ("example.com/Media/Jellyfin//", "https://example.com/Media/Jellyfin"),
    ])
    func normalizes(input: String, expected: String) throws {
        #expect(try ServerAddress(input).url.absoluteString == expected)
    }

    @Test(arguments: ["http://example.com", "ftp://example.com"])
    func rejectsOtherSchemes(input: String) {
        #expect(throws: ServerAddress.ParseError.notHTTPS) { try ServerAddress(input) }
    }

    @Test(arguments: [
        "", "   ", "https://", "https:///path",
        "https://user:secret@example.com", "https://example.com?a=b", "https://example.com#top",
    ])
    func rejectsInvalidInput(input: String) {
        #expect(throws: ServerAddress.ParseError.invalid) { try ServerAddress(input) }
    }

    @Test func accountSurvivesSaving() throws {
        let account = Account(
            id: .init(serverID: "server", userID: "user"),
            server: try ServerAddress("example.com/jellyfin"),
            username: "listener"
        )
        let saved = try JSONEncoder().encode(account)
        #expect(try JSONDecoder().decode(Account.self, from: saved) == account)
    }

    @Test func savedInsecureAddressIsRejected() {
        let saved = Data(#"["http://example.com"]"#.utf8)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode([ServerAddress].self, from: saved)
        }
    }
}
