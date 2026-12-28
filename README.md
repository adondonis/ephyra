# Ephyra

A Jellyfin music client for iPhone and iPad (iOS 26+).

**Works now**

- Sign in to a Jellyfin 12 server over HTTPS, with a password or Quick Connect
- Several saved accounts to switch between, with tokens kept in the Keychain
- Home: Recently Played, Recently Added, Most Played, Playlists and Favorites
- The last loaded Home stays available offline

**Planned**

- Album and playlist pages
- Playback with a queue, background audio and lock screen controls
- Later: offline downloads

## Layout

| Path | Contents |
|---|---|
| `EphyraKit/Sources/EphyraCore` | Models and logic. No Apple-only frameworks, so it builds and tests on Linux. |
| `EphyraKit/Sources/EphyraPlatform` | Apple framework code behind Core protocols. iOS only. |
| `App` | SwiftUI views and view models. |
| `UITests` | Simulator tests that also produce screenshots in CI. |
| `Package.swift`, `xtool.yml` | Build the app on Linux with xtool. |
| `project.yml` | Builds the same sources with Xcode in CI, through XcodeGen. |

The bundle ID is set in both `xtool.yml` and `project.yml`.

## Test on Linux

```sh
swift test --package-path EphyraKit   # quick; skips the server tests
Scripts/test-with-server.sh           # also tests against a throwaway Jellyfin 12.2
```

The script downloads Jellyfin once to `~/.cache/ephyra`. It needs `curl`, `jq` and `ffmpeg`.

## Run on a device from Linux

Needs Swift 6.4, `usbmuxd`, and [xtool](https://github.com/xtool-org/xtool) after `xtool setup`.
Connect the device by USB, unlock it, trust the computer, then run this in the repository root:

```sh
xtool dev
```

On the device, turn on Developer Mode and trust the developer profile if iOS asks.

To install a CI build instead, download `Ephyra-unsigned-ipa`, unzip it, and run
`xtool install Ephyra-unsigned.ipa`.

`xtool dev` is confirmed on a device. The CI route has not been tried yet.

## License

[MPL-2.0](LICENSE)
