# Working on Ephyra

Bug reports and ideas are welcome as [issues](https://github.com/adondonis/ephyra/issues). The rest of this page is for
building the app yourself.

## Layout

| Path | Contents |
|---|---|
| `EphyraKit/Sources/EphyraCore` | Models and logic. No Apple-only frameworks, so it builds and tests on Linux. |
| `EphyraKit/Sources/EphyraPlatform` | Apple framework code behind Core protocols. iOS only. |
| `App` | SwiftUI views and view models. |
| `Widgets` | The Home Screen widgets. They only show what the app writes to a folder that both share. |
| `Icon` | The app icon: `AppIcon.icon` for Xcode, with layers for the looks of iOS 26 and 27, and `AppIcon.png` for xtool, made from `AppIcon.svg`. |
| `UITests` | Simulator tests that also produce screenshots in CI. |
| `Package.swift`, `xtool.yml` | Build the app on Linux with xtool. |
| `project.yml` | Builds the same sources with Xcode in CI, through XcodeGen. |

The bundle ID is set in both `xtool.yml` and `project.yml`.

The buttons of the widgets need App Intents, and only Xcode can write the list of intents that iOS looks for. In a build
with xtool they open the app instead, which then plays.

## Test on Linux

```sh
swift test --package-path EphyraKit   # quick; skips the server tests
Scripts/test-with-server.sh           # also tests against a throwaway Jellyfin 12.2
```

`EPHYRA_TEST_LYRICS=1 swift test --package-path EphyraKit` checks that the online lyrics services still work.

`Scripts/test-with-server.sh` downloads Jellyfin once to `~/.cache/ephyra`. It needs `curl`, `jq` and `ffmpeg`.

## Run on a device from Linux

Needs Swift 6.4, `usbmuxd`, and [xtool](https://github.com/xtool-org/xtool) after `xtool setup`.
Connect the device by USB, unlock it, trust the computer, then run this in the repository root:

```sh
xtool dev
```

On the device, turn on Developer Mode and trust the developer profile if iOS asks.

To install a release instead, download its IPA and run `xtool install` with it. It is not signed, so it cannot be
installed without a tool like xtool, which signs it with your own Apple account. That tool has to keep the app group, or
the widgets stay empty.

`xtool dev` is confirmed on a device. Installing an IPA from GitHub has not been tried yet.

## Release

Describe the version in `.github/releases/v0.2.0.md`, with the title in the first line. Once that is on `master`:

```sh
git tag v0.2.0
git push origin v0.2.0
```

The Release workflow runs the core tests, builds the IPA with the version from the tag, and makes a draft release
with that text, which is public once you publish it on GitHub. To only build an IPA, start the workflow by hand and
download `Ephyra-unsigned-ipa` from the run. If GitHub has no free Mac, the build is canceled after a while; run the
failed jobs again.

Publishing the draft also updates the source for AltStore and SideStore, which is the only file on the branch `altstore`.
Its texts and screenshots come from `.github/altstore/source.json`, and its versions from the published IPAs.
