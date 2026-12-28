import EphyraCore
import SwiftUI

extension View {
    /// Colors a page to match its artwork. Without a color, it looks like any other page.
    func detailBackground(_ color: Color?) -> some View { modifier(DetailBackground(color: color)) }
}

private struct DetailBackground: ViewModifier {
    let color: Color?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppSettings.self) private var settings

    func body(content: Content) -> some View {
        content
            .background(color ?? Color(.systemBackground))
            // The background is always dark, so the page is too. The accent color could be hard to see on it.
            .environment(\.colorScheme, color == nil ? colorScheme : .dark)
            .toolbarColorScheme(color == nil ? nil : .dark, for: .navigationBar)
            .tint(color == nil ? Color.primary : .white)
            .environment(\.highlight, color == nil ? settings.accent.color : .white)
    }
}

/// An icon in a circle, for the buttons next to Play.
struct CircleLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    let size: CGFloat

    init(_ title: LocalizedStringKey, systemImage: String, size: CGFloat = 48) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
    }

    var body: some View {
        Label(title, systemImage: systemImage)
            .labelStyle(.iconOnly)
            .font(size < 48 ? .subheadline.weight(.semibold) : .title3.weight(.medium))
            .frame(width: size, height: size)
            .background(Color.primary.opacity(0.1), in: .circle)
    }
}
