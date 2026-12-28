import EphyraCore
import SwiftUI

/// Downloads an album, playlist or song, then shows how far that is. Another tap cancels it, or removes the download.
struct DownloadButton: View {
    let item: SearchItem
    var size: CGFloat = 48

    @Environment(Downloads.self) private var downloads
    @State private var isRemoving = false

    var body: some View {
        let state = downloads.state(of: item.id)
        Button {
            switch state {
            case .none, .failed: downloads.download(item)
            case .loading, .done: isRemoving = true
            }
        } label: {
            label(for: state)
                .contentTransition(.symbolEffect(.replace))
                .animation(Motion.detail, value: state)
        }
        .confirmationDialog(
            state == .done ? "Remove this download?" : "Cancel this download?", isPresented: $isRemoving,
            titleVisibility: .visible
        ) {
            Button(state == .done ? "Remove Download" : "Cancel Download", role: .destructive) {
                downloads.remove(item.id)
            }
        }
    }

    @ViewBuilder private func label(for state: DownloadState) -> some View {
        switch state {
        case .none: CircleLabel("Download", systemImage: "arrow.down", size: size)
        case .done: CircleLabel("Remove Download", systemImage: "checkmark", size: size)
        case .failed: CircleLabel("Try Download Again", systemImage: "exclamationmark.arrow.circlepath", size: size)
        case .loading(let progress):
            CircleLabel("Cancel Download", systemImage: "stop.fill", size: size)
                .overlay {
                    Circle()
                        .trim(from: 0, to: max(progress, 0.02))
                        .stroke(Color.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(1.25)
                }
                .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
        }
    }
}

/// For menus. Shows nothing once a download is done, because `RemoveDownloadButton` takes over then.
struct DownloadMenuButton: View {
    let item: SearchItem

    @Environment(Downloads.self) private var downloads

    var body: some View {
        let state = downloads.state(of: item.id)
        if state != .none, !downloads.isChosen(item.id) {
            // Its album or playlist decides about it.
            Button(state == .done ? "Downloaded" : "Downloading", systemImage: "checkmark.circle") {}
                .disabled(true)
        } else {
            switch state {
            case .none:
                Button("Download", systemImage: "arrow.down.circle") { downloads.download(item) }
            case .failed:
                Button("Try Download Again", systemImage: "arrow.clockwise") { downloads.download(item) }
            case .loading:
                Button("Cancel Download", systemImage: "xmark.circle") { downloads.remove(item.id) }
            case .done: EmptyView()
            }
        }
    }
}

/// For the bottom of menus. Shows nothing unless the item itself was downloaded.
struct RemoveDownloadButton: View {
    /// Red by itself, because a menu gives icons the app's tint, even next to red text.
    private static let icon = Image(
        uiImage: UIImage(systemName: "xmark.circle")?.withTintColor(.systemRed, renderingMode: .alwaysOriginal)
            ?? UIImage()
    )

    let item: SearchItem

    @Environment(Downloads.self) private var downloads

    var body: some View {
        if downloads.isChosen(item.id), downloads.state(of: item.id) == .done {
            Section {
                Button(role: .destructive) { downloads.remove(item.id) } label: {
                    Label { Text("Remove Download") } icon: { Self.icon }
                }
            }
            // The buttons that open some menus show only an icon.
            .labelStyle(.titleAndIcon)
        }
    }
}
