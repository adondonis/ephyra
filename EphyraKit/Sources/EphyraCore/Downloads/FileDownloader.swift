import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum DownloadEvent: Sendable {
    /// From 0 to 1. Not sent if the size is not known, such as for a file that the server converts.
    case progress(Double)
    /// The file is in the account's `Downloads` folder under this name.
    case finished(file: String)
    case failed(any Error)
}

/// Loads files, also while the app is not running.
///
/// A file ends up as `<account folder>/Downloads/<id>.<type>`. If that folder is gone, so is the reason for the file.
@MainActor
public protocol FileDownloader: AnyObject {
    /// Calls the handler for everything that happens in one account's folder. Nil ends that.
    func listen(in folder: String, handler: ((DownloadEvent, _ id: String) -> Void)?)
    /// The IDs of what is still loading, also from before the app was launched.
    func running(in folder: String) async -> Set<String>
    /// The request may contain the access token: never log it.
    func start(_ request: URLRequest, id: String, in folder: String)
    /// No event follows.
    func cancel(_ ids: Set<String>, in folder: String)
}

public enum AudioFileType {
    /// The system player goes by the ending of a file's name.
    public static func fileExtension(mimeType: String?) -> String {
        switch mimeType?.lowercased() {
        case "audio/flac", "audio/x-flac": "flac"
        case "audio/mpeg", "audio/mp3": "mp3"
        case "audio/aac", "audio/aacp", "audio/x-aac": "aac"
        case "audio/wav", "audio/x-wav", "audio/wave", "audio/vnd.wave": "wav"
        case "audio/aiff", "audio/x-aiff": "aiff"
        default: "m4a"
        }
    }
}
