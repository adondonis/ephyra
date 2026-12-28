import EphyraCore
import SwiftUI

extension View {
    /// Adds the letters at the edge that scroll a list to the names that begin with them.
    /// Needs headings with a `LetterRowID`.
    /// - Parameter key: What the list is sorted by. Nil if it is not in alphabetical order.
    func letterIndex<Item: Sendable>(for pager: Pager<Item>, key: ((Item) -> SortKey?)?) -> some View {
        modifier(LetterIndexed(pager: pager, key: key))
    }
}

private struct LetterIndexed<Item: Sendable>: ViewModifier {
    let pager: Pager<Item>
    let key: ((Item) -> SortKey?)?

    @State private var jump: Task<Void, Never>?
    @State private var isLoading = false

    func body(content: Content) -> some View {
        if let key {
            ScrollViewReader { proxy in
                content
                    .scrollIndicators(.hidden)
                    .overlay {
                        if isLoading {
                            ProgressView()
                                .controlSize(.large)
                                .padding(24)
                                .glassEffect(in: .rect(cornerRadius: 20))
                        }
                    }
                    .overlay(alignment: .trailing) {
                        if !pager.items.isEmpty {
                            LetterBar { scroll(to: $0, key: key, proxy: proxy) }
                        }
                    }
            }
            .onDisappear {
                jump?.cancel()
                isLoading = false
            }
        } else {
            content
        }
    }

    private func scroll(to letter: Int, key: @escaping (Item) -> SortKey?, proxy: ScrollViewProxy) {
        jump?.cancel()
        jump = Task {
            let loaded = pager.items.count
            isLoading = pager.nextOffset != nil
            let index = await pager.index(ofLetter: letter, by: key)
            // A later jump shows its own progress.
            guard !Task.isCancelled else { return }
            isLoading = false
            guard let index else { return }
            // The list has to take in new rows before it can scroll to them.
            if pager.items.count > loaded { try? await Task.sleep(for: .milliseconds(50)) }
            guard !Task.isCancelled else { return }
            guard let group = LetterIndex.groups(of: pager.items, by: key).last(where: { $0.range.contains(index) })
            else { return }
            proxy.scrollTo(LetterRowID.heading(group.range.lowerBound), anchor: .top)
        }
    }
}

/// The letters from top to bottom, to tap or to slide along.
private struct LetterBar: View {
    /// Gets a position in `LetterIndex.letters`.
    let onSelect: (Int) -> Void

    @Environment(\.highlight) private var highlight
    @State private var height: CGFloat = 1
    /// The one under the finger.
    @State private var touched: Int?
    /// Where VoiceOver goes on from.
    @State private var last = 0

    var body: some View {
        VStack(spacing: 0) {
            ForEach(LetterIndex.letters, id: \.self) { letter in
                Text(verbatim: letter)
                    // Not larger with the text size, or the letters would not fit.
                    .font(.system(size: 11, weight: .semibold))
                    .minimumScaleFactor(0.5)
                    // Closer together where the screen is low.
                    .frame(minHeight: 0, maxHeight: 14)
            }
        }
        .foregroundStyle(highlight)
        .frame(width: 16)
        // Easier to hit, without coming closer to the list.
        .padding(.leading, 4)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let count = LetterIndex.letters.count
                    let letter = min(max(Int(value.location.y / max(height, 1) * CGFloat(count)), 0), count - 1)
                    if letter != touched { select(letter) }
                    touched = letter
                }
                .onEnded { _ in touched = nil }
        )
        .sensoryFeedback(.selection, trigger: touched) { $1 != nil }
        .accessibilityElement()
        .accessibilityLabel("Alphabetical Index")
        .accessibilityValue(LetterIndex.letters[last])
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: select(min(last + 1, LetterIndex.letters.count - 1))
            case .decrement: select(max(last - 1, 0))
            @unknown default: break
            }
        }
    }

    private func select(_ letter: Int) {
        last = letter
        onSelect(letter)
    }
}
