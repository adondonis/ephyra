import EphyraCore
import Foundation

/// Text for the user, or nil if the work was only cancelled.
func errorMessage(for error: any Error) -> String? {
    switch error {
    case is CancellationError, URLError.cancelled:
        nil
    case ServerAddress.ParseError.invalid:
        "That is not a valid server address."
    case ServerAddress.ParseError.notHTTPS:
        "Ephyra only connects over HTTPS."
    case JellyfinError.notJellyfin:
        "There is no Jellyfin server at this address."
    case JellyfinError.unsupportedVersion(let version):
        "This server runs Jellyfin \(version). Ephyra needs version 12 or later."
    case JellyfinError.unauthorized:
        "The server did not accept this sign-in."
    case JellyfinError.quickConnectExpired:
        "This code has expired."
    case JellyfinError.http(status: 503):
        "The server is starting. Try again in a moment."
    case JellyfinError.http(let status):
        "The server reported an error (\(status))."
    case JellyfinError.unexpectedResponse:
        "The server sent an answer that Ephyra does not understand."
    case PlaybackError.cellularIsOff:
        "Playing over cellular is turned off in Settings."
    default:
        error.localizedDescription
    }
}
