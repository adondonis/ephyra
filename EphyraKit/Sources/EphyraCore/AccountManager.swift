import Foundation
import Observation

/// The saved accounts, and the one in use.
@MainActor @Observable
public final class AccountManager {
    public private(set) var accounts: [Account]
    public private(set) var activeAccount: Account?
    /// Nil while the active account has to sign in again, or when there is no account.
    public private(set) var session: JellyfinSession?

    /// The device ID in here stays the same for as long as the app is installed.
    public let identity: ClientIdentity

    private let directory: URL
    private let file: URL
    private let caches: URL
    private let tokens: any TokenStore

    /// Restores the accounts saved in `directory` and resumes the last one used.
    /// Data that can be loaded again goes in `caches`.
    public init(
        directory: URL, caches: URL, tokens: any TokenStore, client: String, device: String, version: String
    ) {
        self.directory = directory
        file = directory.appending(path: "accounts.json")
        self.caches = caches
        self.tokens = tokens

        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        accounts = saved?.accounts ?? []
        identity = ClientIdentity(
            client: client, device: device, deviceID: saved?.deviceID ?? UUID().uuidString, version: version
        )
        activate(accounts.first { $0.id == saved?.activeID } ?? accounts.first)
        if saved == nil {
            // Keeps the device ID even if the first sign-in happens after a relaunch.
            try? save()
        }
    }

    /// Saves a new sign-in and switches to it. An existing account gets its token replaced.
    public func add(_ signIn: SignIn) throws {
        try tokens.save(signIn.token, for: signIn.account.id)
        if let index = accounts.firstIndex(where: { $0.id == signIn.account.id }) {
            accounts[index] = signIn.account
        } else {
            accounts.append(signIn.account)
        }
        activate(signIn.account)
        try save()
    }

    public func switchTo(_ id: Account.ID) {
        guard id != activeAccount?.id, let account = accounts.first(where: { $0.id == id }) else { return }
        activate(account)
        try? save()
    }

    /// The active account's profile picture, if it has one.
    public var profileImageURL: URL? {
        guard let session, let tag = activeAccount?.imageTag else { return nil }
        return session.profileImageURL(tag: tag)
    }

    /// Finds out whether the active account's profile picture has changed.
    public func refreshProfileImage() async {
        guard let session else { return }
        do {
            setImageTag(try await session.imageTag(), for: session.account.id)
        } catch {
            // Keep the picture there is, for example while offline.
        }
    }

    func setImageTag(_ tag: String?, for id: Account.ID) {
        guard let index = accounts.firstIndex(where: { $0.id == id }), accounts[index].imageTag != tag else { return }
        accounts[index].imageTag = tag
        if activeAccount?.id == id { activeAccount?.imageTag = tag }
        try? save()
    }

    /// Where to keep an account's cached data. Signing out deletes it.
    public func cacheDirectory(for id: Account.ID) -> URL {
        caches.appending(path: Self.folderName(for: id))
    }

    /// Where to keep what an account cannot load again. Signing out deletes it too.
    public func dataDirectory(for id: Account.ID) -> URL {
        directory.appending(path: Self.folderName(for: id))
    }

    private static func folderName(for id: Account.ID) -> String {
        // The IDs come from a server, so nothing in them may be read as a path.
        let name = [id.serverID, id.userID]
            .map { $0.filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }
            .joined(separator: "-")
        return "Account-\(name)"
    }

    /// Forgets the account at once, then revokes its token if the server can be reached.
    public func signOut(_ id: Account.ID) async {
        guard let account = accounts.first(where: { $0.id == id }) else { return }
        let ending = makeSession(for: account)

        try? tokens.removeToken(for: id)
        accounts.removeAll { $0.id == id }
        if activeAccount?.id == id {
            activate(accounts.first)
        }
        try? save()
        try? FileManager.default.removeItem(at: cacheDirectory(for: id))
        try? FileManager.default.removeItem(at: dataDirectory(for: id))

        try? await ending?.signOut()
    }

    /// Call when the server answers `session` with `JellyfinError.unauthorized`. The account stays saved.
    public func sessionExpired(_ expired: JellyfinSession) {
        let id = expired.account.id
        // A late answer to an old request must not discard a newer token.
        guard let current = try? tokens.token(for: id), current == expired.http.token else { return }
        try? tokens.removeToken(for: id)
        if activeAccount?.id == id {
            session = nil
        }
    }

    private func activate(_ account: Account?) {
        activeAccount = account
        session = account.flatMap(makeSession)
    }

    private func makeSession(for account: Account) -> JellyfinSession? {
        guard let token = try? tokens.token(for: account.id) else { return nil }
        return JellyfinSession(account: account, token: token, identity: identity)
    }

    private struct Saved: Codable {
        var deviceID: String
        var activeID: Account.ID?
        var accounts: [Account]
    }

    private func save() throws {
        let saved = Saved(deviceID: identity.deviceID, activeID: activeAccount?.id, accounts: accounts)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try JSONEncoder().encode(saved).write(to: file, options: .atomic)
    }
}
