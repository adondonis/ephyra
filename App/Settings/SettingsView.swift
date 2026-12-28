import EphyraCore
import SwiftUI

/// The accounts, and below them a page for each kind of setting.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.highlight) private var highlight
    /// Missing while signed out.
    @Environment(MusicLibraries.self) private var libraries: MusicLibraries?

    var body: some View {
        NavigationStack {
            List {
                AccountsSection { dismiss() }
                Section {
                    if let libraries {
                        page("Music Libraries", systemImage: "music.note.house") {
                            MusicLibrariesView(libraries: libraries)
                        }
                    }
                    page("Audio Quality", systemImage: "waveform") { AudioQualityView() }
                    page("Downloads", systemImage: "arrow.down.circle") { DownloadSettingsView() }
                    page("Playback", systemImage: "play.circle") { PlaybackSettingsView() }
                    page("Lyrics", systemImage: "quote.bubble") { LyricsSettingsView() }
                }
                Section {
                    page("Appearance", systemImage: "paintbrush") { AppearanceView() }
                    page("Storage & Privacy", systemImage: "hand.raised") { StorageView() }
                    page("About", systemImage: "info.circle") { AboutView() }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Close")
                }
                // The button brings its own glass.
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .toggleStyle(HighlightToggleStyle(color: highlight))
    }

    private func page(
        _ title: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> some View
    ) -> some View {
        let content = content()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        return NavigationLink { content } label: { Label(title, systemImage: systemImage) }
    }
}

extension Binding {
    /// On while the set does not contain the value.
    static func excludes<Element: Hashable & Sendable>(
        _ value: Element, from set: Binding<Set<Element>>
    ) -> Binding<Bool> where Value == Bool {
        Binding<Bool> {
            !set.wrappedValue.contains(value)
        } set: { isOn in
            if isOn { set.wrappedValue.remove(value) } else { set.wrappedValue.insert(value) }
        }
    }
}

private struct MusicLibrariesView: View {
    let libraries: MusicLibraries

    var body: some View {
        List {
            Section {
                ForEach(libraries.all) { library in
                    Toggle(library.name, isOn: Binding {
                        libraries.isShown(library.id)
                    } set: {
                        libraries.setShown($0, for: library.id)
                    })
                    .disabled(libraries.isShown(library.id) && !libraries.canHide(library.id))
                }
            } footer: {
                if !libraries.all.isEmpty {
                    Text("Music in a library that is turned off is left out of Home, Library, Search, artist pages and stations. Playlists and pins stay complete. This only applies to this account.")
                }
            }
        }
        .overlay {
            if !libraries.all.isEmpty {
                EmptyView()
            } else if let failure = libraries.failure, let message = errorMessage(for: failure) {
                ContentUnavailableView {
                    Label("Could Not Load Libraries", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await libraries.refresh() } }
                }
            } else {
                ProgressView()
            }
        }
        .task { await libraries.refresh() }
    }
}

private struct AudioQualityView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                QualityPicker(title: "Wi-Fi", selection: $settings.wifiQuality)
                QualityPicker(title: "Cellular", selection: $settings.cellularQuality)
                    .disabled(!settings.allowsCellular)
            } footer: {
                Text("Original plays files as they are. Otherwise, your server converts files that are above the limit. A change applies from the next song.")
            }
            Section {
                Toggle("Play Over Cellular", isOn: $settings.allowsCellular)
            }
        }
    }

}

private struct QualityPicker: View {
    let title: LocalizedStringKey
    @Binding var selection: StreamingQuality

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(StreamingQuality.allCases, id: \.self) { quality in
                if quality == .original { Text("Original") } else { Text("\(quality.rawValue) kbps") }
            }
        }
    }
}

private struct DownloadSettingsView: View {
    @Environment(AppSettings.self) private var settings
    /// Missing while signed out.
    @Environment(Downloads.self) private var downloads: Downloads?
    @State private var isDeleting = false

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                QualityPicker(title: "Download Quality", selection: $settings.downloadQuality)
            } footer: {
                Text("Songs that are already on this device keep their quality.")
            }
            Section {
                Toggle("Download Over Cellular", isOn: $settings.downloadsOverCellular)
            }
            Section {
                Toggle("Always Play Downloads", isOn: $settings.prefersDownloads)
            } footer: {
                Text("Plays the downloaded file of a song whenever there is one. Otherwise, downloads only play when streaming is not possible.")
            }
            Section {
                Toggle("Keep Playlists Up to Date", isOn: $settings.updatesDownloadedPlaylists)
            } footer: {
                Text("Downloads songs that are added to a downloaded playlist, and removes those that are taken out. This also works for Favorite Songs.")
            }
            if let downloads {
                Section {
                    LabeledContent("Storage Used", value: Int64(downloads.audioBytes), format: .byteCount(style: .file))
                    Button("Delete All Downloads", role: .destructive) { isDeleting = true }
                        .disabled(downloads.items.isEmpty)
                        .confirmationDialog(
                            "Delete all downloads?", isPresented: $isDeleting, titleVisibility: .visible
                        ) {
                            Button("Delete All Downloads", role: .destructive) { downloads.removeAll() }
                        }
                } footer: {
                    Text("Only the downloads of this account. Nothing is deleted from your server.")
                }
            }
        }
    }
}

private struct PlaybackSettingsView: View {
    @Environment(AppSettings.self) private var settings
    /// Missing while signed out.
    @Environment(Player.self) private var player: Player?

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                Toggle("Autoplay", isOn: $settings.autoplay)
            } footer: {
                Text("Similar music follows once the queue ends. The button in the queue changes it until the app closes.")
            }
            Section {
                Toggle("Volume Leveling", isOn: $settings.levelsVolume)
            } footer: {
                Text("Plays loud songs more quietly, so that songs sound about equally loud. Needs the levels that your server measures with its Audio Normalization task.")
            }
            if let player {
                Section {
                    sleepTimer(of: player)
                } footer: {
                    Text("Pauses the music when the time is up.")
                }
            }
        }
    }

    private func sleepTimer(of player: Player) -> some View {
        LabeledContent("Sleep Timer") {
            Menu {
                if player.sleepTimer != nil {
                    Button("Turn Off", systemImage: "xmark") { player.cancelSleepTimer() }
                }
                ForEach([15, 30, 45, 60], id: \.self) { minutes in
                    Button("\(minutes) Minutes") { player.sleep(after: .seconds(minutes * 60)) }
                }
                Button("End of Song") { player.sleepAtEndOfSong() }
            } label: {
                switch player.sleepTimer {
                case nil: Text("Off")
                case .endOfSong: Text("End of Song")
                case .at(let date):
                    Text(date, style: .timer)
                        .monospacedDigit()
                }
            }
            .menuOrder(.fixed)
        }
    }
}

private struct LyricsSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                Toggle("Keep Screen On", isOn: $settings.lyricsKeepScreenOn)
            } footer: {
                Text("While lyrics are open and music plays. Otherwise, the screen turns off as set in the Settings app.")
            }
            Section {
                Toggle("Online Lyrics", isOn: $settings.usesOnlineLyrics)
            } footer: {
                Text("Sends the title, artist, album and length of songs to the services below while the full player is open. Lyrics on your server always show.")
            }
            if settings.usesOnlineLyrics {
                Section {
                    Toggle("Only if My Server Has None", isOn: $settings.prefersServerLyrics)
                } footer: {
                    Text("Otherwise, the lyrics with the most detail show, such as the time of every word.")
                }
                Section("Services") {
                    ForEach(LyricsSource.online, id: \.self) { service in
                        Toggle(service.name, isOn: .excludes(service, from: $settings.disabledLyricsServices))
                    }
                }
            }
        }
        .animation(Motion.tap, value: settings.usesOnlineLyrics)
    }
}

private struct AppearanceView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                Picker("Theme", selection: $settings.theme) {
                    Text("System").tag(AppTheme.system)
                    Text("Light").tag(AppTheme.light)
                    Text("Dark").tag(AppTheme.dark)
                }
                Picker("Accent Color", selection: $settings.accent) {
                    ForEach(AccentChoice.allCases, id: \.self) { Text($0.title) }
                }
            }
            Section {
                Toggle("Blur Lyrics", isOn: $settings.blursLyrics)
            } footer: {
                Text("Blurs the lines that are not being sung.")
            }
            Section("Home") {
                ForEach(HomeSection.allCases) { section in
                    Toggle(section.title, isOn: .excludes(section, from: $settings.hiddenHomeSections))
                        // One of them has to stay.
                        .disabled(settings.homeSections == [section])
                }
            }
        }
    }
}

private struct StorageView: View {
    @Environment(AppSettings.self) private var settings
    // Both are missing while signed out.
    @Environment(ArtworkSource.self) private var artwork: ArtworkSource?
    @Environment(RecentSearches.self) private var searches: RecentSearches?
    @State private var artworkBytes = 0

    var body: some View {
        @Bindable var settings = settings
        List {
            if let artwork {
                Section {
                    LabeledContent("Artwork", value: Int64(artworkBytes), format: .byteCount(style: .file))
                    Button("Clear Artwork") {
                        artwork.clear()
                        artworkBytes = 0
                    }
                    .disabled(artworkBytes == 0)
                } footer: {
                    Text("Saved artwork shows without waiting for your server. It loads again when it is needed.")
                }
                .onAppear { artworkBytes = artwork.storedBytes }
            }
            if let searches {
                Section {
                    Button("Clear Recent Searches") { searches.clear() }
                        .disabled(searches.items.isEmpty)
                }
            }
            Section {
                Toggle("Pause Play Reporting", isOn: Binding { !settings.reportsPlays } set: { settings.reportsPlays = !$0 })
            } footer: {
                Text("While this is on, your server does not count what you play, and Recently Played and Most Played do not change. It can still tell which files it sends.")
            }
        }
    }
}

private struct AboutView: View {
    private static let repository = URL(string: "https://github.com/adondonis/ephyra")!

    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "") (\(info["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: version)
                Link("Source Code", destination: Self.repository)
                Link("License: MPL 2.0", destination: Self.repository.appending(path: "blob/master/LICENSE"))
            } footer: {
                Text("A music player for Jellyfin.")
            }
            Section {
                ForEach(LyricsSource.online, id: \.self) { service in
                    if let website = service.website { Link(service.name, destination: website) }
                }
            } header: {
                Text("Lyrics")
            } footer: {
                Text("Online lyrics come from these services.")
            }
        }
    }
}

extension AccentChoice {
    var color: Color {
        switch self {
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .green: .green
        case .teal: .teal
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .purple: "Purple"
        case .pink: "Pink"
        case .red: "Red"
        case .orange: "Orange"
        case .green: "Green"
        case .teal: "Teal"
        }
    }
}

/// Puts the theme on the whole window, so that sheets follow it too. Invisible.
struct ThemeSetter: UIViewRepresentable {
    let theme: AppTheme

    func makeUIView(context: Context) -> SetterView { SetterView() }
    func updateUIView(_ view: SetterView, context: Context) {
        view.style = switch theme {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    final class SetterView: UIView {
        var style = UIUserInterfaceStyle.unspecified {
            didSet { window?.overrideUserInterfaceStyle = style }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            window?.overrideUserInterfaceStyle = style
        }
    }
}
