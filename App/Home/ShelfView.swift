import EphyraCore
import SwiftUI

/// One horizontally scrolling section of Home.
struct ShelfView: View {
    let section: HomeSection
    let shelf: Shelf
    let retry: () async -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass

    private var cardWidth: CGFloat {
        sizeClass == .regular ? 200 : 160
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
                .padding(.horizontal)
            if let items = shelf.items {
                row {
                    ForEach(items) { item in
                        MusicCard(item: item)
                            .frame(width: cardWidth)
                    }
                }
            } else if let failure = shelf.failure {
                HStack {
                    Text(errorMessage(for: failure) ?? "")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Try Again") { Task { await retry() } }
                }
                .padding(.horizontal)
            } else {
                row {
                    ForEach(0..<6, id: \.self) { _ in
                        MusicCard.placeholder
                            .frame(width: cardWidth)
                    }
                }
                .scrollDisabled(true)
                .accessibilityElement()
                .accessibilityLabel("Loading")
            }
        }
    }

    @ViewBuilder private var header: some View {
        if section.hasFullList, shelf.items != nil {
            NavigationLink(value: section) {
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

    private func row(@ViewBuilder cards: () -> some View) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 16) {
                cards()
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
        case .favorites: "Favorites"
        }
    }

    /// The other sections only ever show their first items.
    var hasFullList: Bool {
        self == .playlists || self == .favorites
    }
}
