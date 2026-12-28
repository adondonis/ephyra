@testable import EphyraCore
import Foundation
import Testing

private final class MemoryTokenStore: TokenStore {
    var tokens: [Account.ID: String] = [:]
    func token(for id: Account.ID) -> String? { tokens[id] }
    func save(_ token: String, for id: Account.ID) { tokens[id] = token }
    func removeToken(for id: Account.ID) { tokens[id] = nil }
}

@MainActor
final class AccountManagerTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let tokens = MemoryTokenStore()

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Reads the saved state again, like a relaunch.
    private func launch() -> AccountManager {
        AccountManager(
            directory: directory, caches: directory.appending(path: "caches"), tokens: tokens,
            client: "Ephyra", device: "Test", version: "1"
        )
    }

    private func signIn(_ user: String, token: String = "token") throws -> SignIn {
        SignIn(
            account: Account(
                id: .init(serverID: "server", userID: user),
                server: try ServerAddress("unreachable.invalid"),
                username: user
            ),
            token: token
        )
    }

    @Test func startsEmpty() {
        let manager = launch()
        #expect(manager.accounts.isEmpty)
        #expect(manager.activeAccount == nil)
        #expect(manager.session == nil)
    }

    @Test func deviceIDSurvivesRelaunch() {
        #expect(launch().identity.deviceID == launch().identity.deviceID)
    }

    @Test func relaunchRestoresLastUsedAccount() throws {
        let manager = launch()
        try manager.add(signIn("alice"))
        try manager.add(signIn("bob"))
        manager.switchTo(try signIn("alice").account.id)

        let relaunched = launch()
        #expect(relaunched.accounts.map(\.username) == ["alice", "bob"])
        #expect(relaunched.session?.account.username == "alice")
    }

    @Test func relaunchRemembersTheProfilePicture() async throws {
        let manager = launch()
        try manager.add(signIn("alice"))
        #expect(manager.profileImageURL == nil)
        manager.setImageTag("picture", for: try signIn("alice").account.id)

        let relaunched = launch()
        #expect(relaunched.profileImageURL?.query()?.contains("tag=picture") == true)
        await relaunched.refreshProfileImage() // the server cannot be reached
        #expect(relaunched.profileImageURL != nil)
        relaunched.setImageTag(nil, for: try signIn("alice").account.id)
        #expect(relaunched.profileImageURL == nil)
    }

    @Test func tokenIsNotWrittenToTheAccountFile() throws {
        try launch().add(signIn("alice", token: "very-secret"))
        let saved = try String(contentsOf: directory.appending(path: "accounts.json"), encoding: .utf8)
        #expect(saved.contains("alice"))
        #expect(!saved.contains("very-secret"))
    }

    @Test func signingInAgainReplacesTheToken() throws {
        let manager = launch()
        try manager.add(signIn("alice", token: "old"))
        try manager.add(signIn("alice", token: "new"))
        #expect(manager.accounts.count == 1)
        #expect(manager.session?.http.token == "new")
    }

    @Test func missingTokenAsksForSignInButKeepsTheAccount() throws {
        try launch().add(signIn("alice"))
        tokens.tokens = [:]
        let relaunched = launch()
        #expect(relaunched.activeAccount?.username == "alice")
        #expect(relaunched.session == nil)
    }

    @Test func expiredSessionKeepsTheAccount() throws {
        let manager = launch()
        try manager.add(signIn("alice"))
        manager.sessionExpired(try #require(manager.session))
        #expect(manager.session == nil)
        #expect(manager.activeAccount?.username == "alice")
        #expect(tokens.tokens.isEmpty)
    }

    @Test func lateExpiryDoesNotDiscardANewerToken() throws {
        let manager = launch()
        try manager.add(signIn("alice", token: "old"))
        let old = try #require(manager.session)
        try manager.add(signIn("alice", token: "new"))
        manager.sessionExpired(old)
        #expect(manager.session?.http.token == "new")
    }

    @Test func signOutDeletesOnlyThatAccountsCache() async throws {
        let manager = launch()
        try manager.add(signIn("alice"))
        try manager.add(signIn("bob"))
        let alice = manager.cacheDirectory(for: try signIn("alice").account.id)
        let bob = manager.cacheDirectory(for: try signIn("bob").account.id)
        for directory in [alice, bob] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        await manager.signOut(try signIn("alice").account.id)
        #expect(!FileManager.default.fileExists(atPath: alice.path))
        #expect(FileManager.default.fileExists(atPath: bob.path))
    }

    @Test func signOutDeletesOnlyThatAccountsData() async throws {
        let manager = launch()
        let alice = try signIn("alice"), bob = try signIn("bob")
        for signIn in [alice, bob] {
            try manager.add(signIn)
            try FileManager.default.createDirectory(
                at: manager.dataDirectory(for: signIn.account.id), withIntermediateDirectories: true
            )
        }
        await manager.signOut(alice.account.id)
        #expect(!FileManager.default.fileExists(atPath: manager.dataDirectory(for: alice.account.id).path))
        #expect(FileManager.default.fileExists(atPath: manager.dataDirectory(for: bob.account.id).path))
        #expect(launch().accounts.map(\.id) == [bob.account.id])
    }

    @Test func cacheDirectoryCannotEscape() {
        let caches = directory.appending(path: "caches")
        let path = launch().cacheDirectory(for: .init(serverID: "../..", userID: "/etc")).standardizedFileURL.path
        #expect(path == caches.appending(path: "Account--etc").standardizedFileURL.path)
    }

    @Test func signOutWorksWhenTheServerIsUnreachable() async throws {
        let manager = launch()
        try manager.add(signIn("alice"))
        try manager.add(signIn("bob"))
        await manager.signOut(try signIn("bob").account.id)
        #expect(manager.accounts.map(\.username) == ["alice"])
        #expect(manager.session?.account.username == "alice")
        #expect(tokens.tokens.count == 1)

        await manager.signOut(try signIn("alice").account.id)
        #expect(manager.activeAccount == nil)
        #expect(launch().accounts.isEmpty)
    }
}
