# Ephyra

A Jellyfin music client for iPhone and iPad (iOS 26+).

**Works now**

- Sign in to a Jellyfin 12 server over HTTPS, with a password or Quick Connect
- Several saved accounts to switch between, with tokens kept in the Keychain
- Home: Recently Played, Recently Added, Most Played and Playlists
- Library: playlists, artists, albums, songs and genres, and a search across all of them that remembers which results were opened
- Up to six albums, playlists and songs pinned to the top of the library
- Favorite songs as a playlist, first among the playlists, which can be sorted by name, last change or creation
- Songs in a playlist sorted by title, artist, album or how recently they were added, remembered for each playlist
- New playlists, which other users of the server cannot see at first, and a page to change the name, cover and access of a playlist (Jellyfin only lets administrators change covers)
- Album pages, with a text about the album, separated by disc and with more by the same artist, and playlist pages, both colored to match their artwork
- Artist pages with a large photo, the latest album, top songs, albums and similar artists from the library
- Playback with a queue and a history of what was played, shuffle, repeat, autoplay of similar music, background audio and lock screen controls, including favorites
- Swiping a song to the right plays it next or adds it to the queue, which comes before the rest of the album or playlist
- Mini player that shrinks into the tab bar when scrolling down
- Lyrics from the server, Better Lyrics, lrc.red, LRCLIB or NetEase, whichever is richest, with word timing, different singers, background vocals and dots during a silence; the screen can stay on while they play
- Full player with audio quality, favorites, AirPlay and volume, and a menu to add a song to a playlist or start a station from it
- Downloads of albums, playlists and songs, which go on in the background and play when the server cannot be reached
- The last loaded Home stays available offline
- Settings:
  - which of an account's music libraries to show
  - a quality limit each for Wi-Fi and cellular, or no music over cellular at all
  - autoplay from the start, volume leveling with the levels that Jellyfin measures, and a sleep timer
  - download quality, downloads over cellular, whether downloads always play first, and whether downloaded playlists follow the server
  - which lyrics services to ask, if any, and whether to ask them only for songs without lyrics on the server
  - whether the screen stays on while lyrics are open and music plays
  - theme, accent color, blurred lyrics and the sections of Home
  - clearing saved artwork and recent searches, and pausing the reports that the server counts plays with

**Planned**

- Equalizer, gapless playback and crossfade

## Lyrics services

While the full player is open, looking for lyrics sends each song's title, artist, album and length to [Better Lyrics](https://betterlyrics.org),
[lrc.red](https://lrc.red), [LRCLIB](https://lrclib.net) and [NetEase Cloud Music](https://music.163.com), with the
name of the app and a link to this repository, but nothing about the user or their server. The settings can turn off each service, or all of them. `EPHYRA_TEST_LYRICS=1 swift test --package-path EphyraKit` checks that they still work.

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
