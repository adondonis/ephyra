import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ServerInfo: Hashable, Sendable {
    public let id: String
    public let name: String
    public let version: String
}

public struct QuickConnectRequest: Hashable, Sendable {
    /// Shown to the user, who enters it in a signed-in Jellyfin app.
    public let code: String
    let secret: String
}

/// The result of signing in. Keep the token in the Keychain.
public struct SignIn: Sendable {
    public let account: Account
    public let token: String
}

/// Everything that works before signing in.
public struct JellyfinClient: Sendable {
    private let server: ServerAddress
    private let http: HTTP

    public init(server: ServerAddress, identity: ClientIdentity) {
        self.init(server: server, http: HTTP(baseURL: server.url, identity: identity))
    }

    /// Lets tests reach a local server without HTTPS.
    init(server: ServerAddress, http: HTTP) {
        self.server = server
        self.http = http
    }

    /// Confirms that the address belongs to a supported Jellyfin server.
    public func serverInfo() async throws -> ServerInfo {
        struct Response: Decodable {
            let id: String
            let serverName: String?
            let version: String
        }
        let response: Response
        do {
            response = try await http.get("System/Info/Public")
        } catch JellyfinError.unexpectedResponse, JellyfinError.unauthorized, JellyfinError.http(status: 404) {
            throw JellyfinError.notJellyfin
        }
        guard Self.isSupported(version: response.version) else {
            throw JellyfinError.unsupportedVersion(response.version)
        }
        return ServerInfo(
            id: response.id, name: response.serverName ?? "Jellyfin", version: response.version
        )
    }

    static func isSupported(version: String) -> Bool {
        guard let major = version.split(separator: ".").first.flatMap({ Int($0) }) else { return false }
        return major >= 12
    }

    /// Signing in again as the same user on this device revokes that user's earlier token.
    public func signIn(username: String, password: String) async throws -> SignIn {
        struct Body: Encodable {
            let username: String
            let pw: String
        }
        return signIn(from: try await http.post(
            "Users/AuthenticateByName", body: Body(username: username, pw: password)
        ))
    }

    public func isQuickConnectEnabled() async throws -> Bool {
        try await http.get("QuickConnect/Enabled")
    }

    public func startQuickConnect() async throws -> QuickConnectRequest {
        let response: QuickConnectResponse = try await http.post("QuickConnect/Initiate")
        return QuickConnectRequest(code: response.code, secret: response.secret)
    }

    public func isApproved(_ request: QuickConnectRequest) async throws -> Bool {
        do {
            let response: QuickConnectResponse = try await http.get(
                "QuickConnect/Connect", query: ["secret": request.secret]
            )
            return response.authenticated
        } catch JellyfinError.http(status: 404) {
            throw JellyfinError.quickConnectExpired
        }
    }

    /// Waits until the user approves the code, then signs in. Cancel the task to stop.
    public func signIn(
        whenApproved request: QuickConnectRequest, checkingEvery interval: Duration = .seconds(3)
    ) async throws -> SignIn {
        while true {
            do {
                if try await isApproved(request) {
                    return try await signIn(approved: request)
                }
            } catch is URLError {
                // Expected when the user leaves the app to approve the code. Keep trying.
                try Task.checkCancellation()
            }
            try await Task.sleep(for: interval)
        }
    }

    func signIn(approved request: QuickConnectRequest) async throws -> SignIn {
        struct Body: Encodable {
            let secret: String
        }
        return signIn(from: try await http.post(
            "Users/AuthenticateWithQuickConnect", body: Body(secret: request.secret)
        ))
    }

    private func signIn(from response: AuthenticationResponse) -> SignIn {
        SignIn(
            account: Account(
                id: .init(serverID: response.serverId, userID: response.user.id),
                server: server,
                username: response.user.name,
                imageTag: response.user.primaryImageTag
            ),
            token: response.accessToken
        )
    }
}

private struct QuickConnectResponse: Decodable {
    let authenticated: Bool
    let secret: String
    let code: String
}

private struct AuthenticationResponse: Decodable {
    struct User: Decodable {
        let id: String
        let name: String
        let primaryImageTag: String?
    }

    let accessToken: String
    let serverId: String
    let user: User
}
