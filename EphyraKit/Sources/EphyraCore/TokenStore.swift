/// Keeps access tokens somewhere safe. The app uses the Keychain.
public protocol TokenStore {
    func token(for id: Account.ID) throws -> String?
    func save(_ token: String, for id: Account.ID) throws
    func removeToken(for id: Account.ID) throws
}
