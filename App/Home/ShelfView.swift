import EphyraCore
import SwiftUI

/// One horizontally scrolling section of Home.
struct ShelfView: View {
    let section: HomeSection
    let shelf: Shelf
    let retry: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
                .padding(.horizontal)
            if let items = shelf.items {
                CardRow(items: items)
            } else if let failure = shelf.failure {
                HStack {
                    Text(errorMessage(for: failure) ?? "")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Try Again") { Task { await retry() } }
                }
                .padding(.horizontal)
            } else {
                CardRow(items: nil)
                    .scrollDisabled(true)
                .accessibilityElement()
                .accessibilityLabel("Loading")
            }
        }
        .animation(Motion.detail, value: shelf.items == nil)
    }

    @ViewBuilder private var header: some View {
        if let fullList = section.fullList, shelf.items != nil {
            NavigationLink(value: fullList) {
                HStack(spacing: 4) {
                    Text(section.title)
                    Image(systemName: "chevron.forward")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
        } else {
            Text(section.title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Cards side by side that scroll horizontally.
struct CardRow: View {
    /// Nil shows placeholders.
    let items: [HomeItem]?
    var onOpen: ((HomeItem) -> Void)?

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let width: CGFloat = sizeClass == .regular ? 200 : 160
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 16) {
                if let items {
                    ForEach(items) { item in
                        MusicCardLink(item: item, onOpen: onOpen)
                            .frame(width: width)
                    }
                } else {
                    ForEach(0..<6, id: \.self) { _ in
                        MusicCard.placeholder
                            .frame(width: width)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }
}

extension HomeSection {
    var title: LocalizedStringKey {
        switch self {
        case .recentlyPlayed: "Recently Played"
        case .recentlyAdded: "Recently Added"
        case .mostPlayed: "Most Played"
        case .playlists: "Playlists"
        }
    }

    /// The other sections only ever show their first items.
    var fullList: LibrarySection? {
        switch self {
        case .playlists: .playlists
        case .recentlyPlayed, .recentlyAdded, .mostPlayed: nil
        }
    }
}
