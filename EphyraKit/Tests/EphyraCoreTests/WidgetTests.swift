@testable import EphyraCore
import Foundation
import Testing

struct WidgetTests {
    private let account = Account.ID(serverID: "s", userID: "u")

    private func id(_ name: String) -> ItemID { ItemID(serverID: "s", itemID: name) }

    private func album(_ name: String) -> Album {
        Album(id: id(name), title: name, artist: "Band", isFavorite: false, artwork: Artwork(itemID: id(name), tag: "1"))
    }

    private func track(_ name: String, on album: String?) -> Track {
        Track(
            id: id(name), title: name, artist: "Singer", albumID: album.map(id), albumTitle: album, albumArtist: "Band",
            isFavorite: false, playCount: 0, artwork: album.map { Artwork(itemID: id($0), tag: "1") }
        )
    }

    @Test func currentSongIsFeaturedAndItsAlbumLeavesTheList() {
        var content = WidgetContent(account: account)
        content.update(albums: [album("a"), album("b"), album("c")], hasCurrent: false)
        #expect(content.featured?.title == "a")
        #expect(content.recent.map(\.title) == ["b", "c"])

        content.update(track: track("song", on: "c"), isPlaying: true)
        #expect(content.isPlaying)
        #expect(content.featured?.title == "song")
        #expect(content.featured?.music == WidgetMusic(album: id("c"), track: id("song")))
        #expect(content.recent.map(\.title) == ["a", "b"])

        // An album that the server has not listed yet.
        content.update(track: track("other", on: "d"), isPlaying: true)
        #expect(content.recent.map(\.title) == ["c", "a", "b"])
        #expect(content.recent.first?.subtitle == "Band")
    }

    @Test func lastSongStaysUntilSomethingElseWasPlayed() {
        var content = WidgetContent(account: account)
        content.update(track: track("song", on: "a"), isPlaying: true)
        content.update(track: nil, isPlaying: false)
        #expect(!content.isPlaying)
        #expect(content.featured?.title == "song")

        content.update(albums: [album("a"), album("b")], hasCurrent: false)
        #expect(content.featured?.title == "song")
        content.update(albums: [album("b"), album("a")], hasCurrent: true)
        #expect(content.featured?.title == "song")
        content.update(albums: [album("b"), album("a")], hasCurrent: false)
        #expect(content.featured?.title == "b")
        content.update(albums: [], hasCurrent: false)
        #expect(content.featured == nil)
    }

    @Test func fillsTheLargestWidget() {
        var content = WidgetContent(account: account)
        content.update(albums: (0..<20).map { album("\($0)") }, hasCurrent: false)
        #expect(content.recent.count == 6)
        content.update(track: track("song", on: "new"), isPlaying: true)
        #expect(content.recent.count == 6)
        // Without an album, no row has to go.
        content.update(track: track("single", on: nil), isPlaying: true)
        #expect(content.recent.first?.title == "new")
    }

    @Test func actionsSurviveAsURLs() throws {
        let actions: [WidgetAction] = [
            .pause, .play(WidgetMusic(album: id("a&b=ü"))), .play(WidgetMusic(track: id("t"))),
            .play(WidgetMusic(album: id("a"), track: id("t"))),
        ]
        for action in actions { #expect(WidgetAction(url: action.url) == action) }
        for text in ["https://play?server=s&album=a", "ephyra://play", "ephyra://play?server=s", "ephyra://other"] {
            #expect(WidgetAction(url: try #require(URL(string: text))) == nil)
        }
    }

    @Test func storeKeepsOnlyTheImagesInUse() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let store = WidgetStore(directory: directory)
        defer { store.clear() }
        #expect(store.content() == nil)

        var content = WidgetContent(account: account)
        content.update(albums: [album("a"), album("b")], hasCurrent: false)
        try store.save(content)
        #expect(store.content() == content)
        let artwork = try #require(album("a").artwork)
        try store.save(Data([1]), for: artwork)
        try store.save(content)
        #expect(store.hasImage(for: artwork))

        content.update(albums: [album("b")], hasCurrent: false)
        try store.save(content)
        #expect(!store.hasImage(for: artwork))
        store.clear()
        #expect(store.content() == nil)
    }

    @Test func artworkCannotLeaveItsFolder() {
        let store = WidgetStore(directory: URL(filePath: "/shared"))
        let file = store.artworkFile(for: Artwork(itemID: id("../../a"), tag: "/b"))
        #expect(file.path == "/shared/Artwork/s-a-b.jpg")
    }

    @Test func findsTheGroupThatTheAppWasSignedWith() throws {
        func profile(_ groups: [String]) throws -> Data {
            let plist = ["Entitlements": ["com.apple.security.application-groups": groups]]
            let xml = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            // Signed profiles have other bytes around the XML.
            return Data([0x30, 0x82, 0xFF]) + xml + Data([0xA0, 0x00])
        }
        let own = "group.dev.ephyra.Ephyra"
        #expect(AppGroup.identifier(inProfile: nil) == own)
        #expect(AppGroup.identifier(inProfile: Data("broken".utf8)) == own)
        #expect(AppGroup.identifier(inProfile: try profile([])) == own)
        #expect(AppGroup.identifier(inProfile: try profile(["group.other", "\(own).TEAM"])) == "\(own).TEAM")
        #expect(AppGroup.identifier(inProfile: try profile(["group.XTL-1.dev.ephyra.Ephyra"]))
            == "group.XTL-1.dev.ephyra.Ephyra")
    }
}
