#if os(iOS)
import EphyraCore
import Foundation
import Security

public struct KeychainTokenStore: TokenStore {
    public struct Failure: LocalizedError {
        let status: OSStatus

        public var errorDescription: String? {
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
            return "The Keychain could not be used: \(reason)"
        }
    }

    public init() {}

    public func token(for id: Account.ID) throws -> String? {
        var query = item(for: id)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        return String(data: data, encoding: .utf8)
    }

    public func save(_ token: String, for id: Account.ID) throws {
        let values: [CFString: Any] = [
            kSecValueData: Data(token.utf8),
            // Readable while locked, so background playback can keep talking to the server.
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(item(for: id) as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            let new = item(for: id).merging(values) { $1 }
            status = SecItemAdd(new as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    public func removeToken(for id: Account.ID) throws {
        let status = SecItemDelete(item(for: id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }

    private func item(for id: Account.ID) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "Jellyfin access token",
            kSecAttrAccount: "\(id.serverID)/\(id.userID)",
        ]
    }
}
#endif
