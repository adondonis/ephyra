import Foundation

/// The files that the app shares with its widgets.
public struct WidgetStore: Sendable {
    private let directory: URL
    private var contentFile: URL { directory.appending(path: "content.json") }
    private var artworkDirectory: URL { directory.appending(path: "Artwork") }

    public init(directory: URL) {
        self.directory = directory
    }

    /// Nil if nobody is signed in, or if the app has not written anything yet.
    public func content() -> WidgetContent? {
        (try? Data(contentsOf: contentFile)).flatMap { try? JSONDecoder().decode(WidgetContent.self, from: $0) }
    }

    public func save(_ content: WidgetContent) throws {
        try FileManager.default.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(content).write(to: contentFile, options: .atomic)
        // Images that no widget shows anymore.
        let used = Set(content.artworks.map { artworkFile(for: $0).lastPathComponent })
        let stored = (try? FileManager.default.contentsOfDirectory(atPath: artworkDirectory.path)) ?? []
        for name in stored where !used.contains(name) {
            try? FileManager.default.removeItem(at: artworkDirectory.appending(path: name))
        }
    }

    public func clear() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Where the image is, if it was saved.
    public func artworkFile(for artwork: Artwork) -> URL {
        // The IDs come from a server, so nothing in them may be read as a path.
        let name = [artwork.itemID.serverID, artwork.itemID.itemID, artwork.tag]
            .map { $0.filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }
            .joined(separator: "-")
        return artworkDirectory.appending(path: "\(name).jpg")
    }

    public func hasImage(for artwork: Artwork) -> Bool {
        FileManager.default.fileExists(atPath: artworkFile(for: artwork).path)
    }

    public func save(_ jpeg: Data, for artwork: Artwork) throws {
        try jpeg.write(to: artworkFile(for: artwork), options: .atomic)
    }
}

/// The name of the folder that the app and its widgets share.
enum AppGroup {
    static let name = "dev.ephyra.Ephyra"

    /// xtool, AltStore and SideStore each add something to the name when they sign the app, so the real one is only in
    /// the profile that they put in the bundle.
    static func identifier(inProfile profile: Data?) -> String {
        guard let profile, let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: Data(profile[start.lowerBound..<end.upperBound]), format: nil
              ) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String],
              let group = groups.first(where: { $0.contains(name) })
        else { return "group.\(name)" }
        return group
    }
}

#if os(iOS)
extension WidgetStore {
    /// Nil if the app was signed without its group. The widgets then have nothing to show.
    public static let shared: WidgetStore? = {
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier(inProfile: profile))
            .map { WidgetStore(directory: $0.appending(path: "Widgets")) }
    }()
}
#endif
