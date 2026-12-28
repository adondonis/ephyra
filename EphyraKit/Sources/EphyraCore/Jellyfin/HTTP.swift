import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends requests to one server, with the authorization header Jellyfin 12 requires.
struct HTTP: Sendable {
    let baseURL: URL
    let identity: ClientIdentity
    var token: String?

    private static let session: URLSession = {
        // Ephemeral: responses hold private data, so nothing is cached to disk.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    func get<Response: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> Response {
        try decode(await send("GET", path, query: query))
    }

    func post<Response: Decodable>(_ path: String, body: (any Encodable)? = nil) async throws -> Response {
        try decode(await send("POST", path, body: body))
    }

    @discardableResult
    func send(
        _ method: String, _ path: String, query: [String: String] = [:], body: (any Encodable)? = nil
    ) async throws -> Data {
        var request = request(method, path, query: query)
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try Self.encoder.encode(body)
        }
        return try await send(request)
    }

    /// Jellyfin expects the content of images as Base64.
    func upload(_ image: Data, type: String, to path: String) async throws {
        var request = request("POST", path)
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        request.httpBody = image.base64EncodedData()
        _ = try await send(request)
    }

    private func request(_ method: String, _ path: String, query: [String: String] = [:]) -> URLRequest {
        var request = URLRequest(url: url(path, query: query))
        request.httpMethod = method
        request.setValue(identity.authorizationHeader(token: token), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await Self.session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            throw JellyfinError.unexpectedResponse
        }
        switch status {
        case 200..<300: return data
        case 401: throw JellyfinError.unauthorized
        default: throw JellyfinError.http(status: status)
        }
    }

    func url(_ path: String, query: [String: String]) -> URL {
        let url = baseURL.appending(path: path)
        guard !query.isEmpty else { return url }
        return url.appending(queryItems: query.sorted { $0.key < $1.key }.map { .init(name: $0.key, value: $0.value) })
    }

    private func decode<Response: Decodable>(_ data: Data) throws -> Response {
        do {
            return try Self.decoder.decode(Response.self, from: data)
        } catch {
            throw JellyfinError.unexpectedResponse
        }
    }

    // Jellyfin writes keys as `AccessToken`; Swift properties are `accessToken`.
    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .custom { path in
            let key = path.last!.stringValue
            return Key(stringValue: key.prefix(1).lowercased() + key.dropFirst())
        }
        return decoder
    }()

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .custom { path in
            let key = path.last!.stringValue
            return Key(stringValue: key.prefix(1).uppercased() + key.dropFirst())
        }
        return encoder
    }()

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}
