import SwiftUI

/// The first two lines of a text. If there is more, a tap opens all of it.
struct OverviewText: View {
    let title: String
    let text: String

    @State private var fullHeight: CGFloat = 0
    @State private var shownHeight: CGFloat = 0
    @State private var isOpen = false

    var body: some View {
        // Half a point allows for rounding.
        let isCut = fullHeight > shownHeight + 0.5
        Button { isOpen = true } label: {
            // Paragraphs run on here, or an empty line could take up half the space.
            let preview = Text(text.split(whereSeparator: \.isNewline).joined(separator: " "))
            preview
                .lineLimit(2)
                .foregroundStyle(.secondary)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { shownHeight = $0 }
                .background(alignment: .top) {
                    preview
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { fullHeight = $0 }
                        .hidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .mask {
                    Rectangle()
                        .overlay(alignment: .bottomTrailing) {
                            if isCut { fade.blendMode(.destinationOut) }
                        }
                        .compositingGroup()
                }
                .overlay(alignment: .bottomTrailing) {
                    if isCut { more }
                }
                .multilineTextAlignment(.leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .font(.subheadline)
        .allowsHitTesting(isCut)
        .accessibilityElement()
        .accessibilityLabel(text)
        .accessibilityAddTraits(isCut ? .isButton : .isStaticText)
        .accessibilityAction { if isCut { isOpen = true } }
        .overviewSheet(isPresented: $isOpen, title: title, text: text)
    }

    private var more: some View {
        Text("MORE")
            .fontWeight(.bold)
    }

    /// Clears the end of the last line for `more`.
    private var fade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 48)
            more
                .hidden()
                .background(.black)
        }
        .fixedSize(horizontal: true, vertical: true)
    }
}

extension View {
    /// Shows a whole text about an album or artist.
    func overviewSheet(isPresented: Binding<Bool>, title: String, text: String) -> some View {
        modifier(OverviewSheet(isPresented: isPresented, title: title, text: text))
    }
}

private struct OverviewSheet: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let text: String

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            NavigationStack {
                ScrollView {
                    Text(text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(DetailMetrics.margin)
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { isPresented = false }
                    }
                }
            }
            // The sheet follows the page, which can be dark while the system is light.
            .preferredColorScheme(colorScheme)
        }
    }
}
