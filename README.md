<img src="Icon/AppIcon.png" width="128" alt="Ephyra's icon">

# Ephyra

**Your own music collection, in an app that feels at home on iPhone and iPad.**

Ephyra plays the music on your [Jellyfin](https://jellyfin.org) server. Jellyfin is free software that lets you keep
your music, films and shows on a computer of your own. Ephyra is built only for the music.

<p>
  <img src=".github/images/artist.jpg" width="32%" alt="An artist's page with a large photo, their latest album and top songs">
  <img src=".github/images/lyrics.jpg" width="32%" alt="The full player with lyrics that light up word by word">
  <img src=".github/images/downloads.jpg" width="32%" alt="Downloaded albums, with the mini player below them">
</p>

## What it's like

- **Your library, front and center.** See what you played and added lately, pin your favorites to the top, and browse by
  artist, album, song, genre or playlist.
- **A player that stays out of the way.** It waits in a small bar at the bottom, and grows to fill the screen when you
  want it, with a layout of its own on iPad.
- **A queue that is yours.** Swipe a song to play it next or save it for later. What you add stays apart from the album
  or playlist you were listening to.
- **Lyrics that follow along,** word by word when available.
- **Widgets for the Home Screen,** in several sizes, to see what is playing and go back to what you played before.
- **Music without a connection.** Download albums, playlists and songs for when your server is out of reach.
- **Playlists you can shape.** Create, sort and rename them, and choose who can see them.
- **Your choice of details,** such as sound quality on Wi-Fi and cellular, a sleep timer, themes and accent colors.

Gapless playback, crossfade and an equalizer are planned.

## Try it

You need:

- an iPhone or iPad with iOS or iPadOS 26 or later
- a Jellyfin 12 server with an `https://` address
- a tool that installs apps from outside the App Store, such as [AltStore](https://altstore.io) or
  [SideStore](https://sidestore.io)

In AltStore or SideStore, add this address as a source to install Ephyra and get its updates:

```
https://raw.githubusercontent.com/adondonis/ephyra/altstore/source.json
```

You can also download each version yourself from the [Releases](https://github.com/adondonis/ephyra/releases) page.
Then open Ephyra, enter your server's address, and sign in with your password or Quick Connect.

Something broke, or feels wrong? Please [tell us](https://github.com/adondonis/ephyra/issues).

## Your privacy

Ephyra has no ads, no tracking and no account of its own. Your music and your login stay between you and your server.

The one exception is lyrics. When you open the full player, Ephyra looks for the best ones online, which sends the
song's title, artist, album and length to [Better Lyrics](https://betterlyrics.org), [lrc.red](https://lrc.red),
[LRCLIB](https://lrclib.net) and [NetEase Cloud Music](https://music.163.com). Nothing about
your account or server is sent, and you can turn off any or all of them in the settings.

## For developers

Ephyra is written in Swift and SwiftUI, and can be built on Linux as well as on a Mac.
[CONTRIBUTING.md](CONTRIBUTING.md) explains how.

Ephyra is an independent project, not made by the Jellyfin team. It is open source under the [MPL-2.0](LICENSE) license.
