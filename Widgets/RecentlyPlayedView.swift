import EphyraCore
import SwiftUI
import WidgetKit

struct RecentlyPlayedView: View {
    let content: WidgetContent?

    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let content, let featured = content.featured {
                switch family {
                case .systemSmall: SmallLayout(item: featured, isPlaying: content.isPlaying)
                case .systemMedium: MediumLayout(item: featured, isPlaying: content.isPlaying)
                case .systemLarge: LargeLayout(item: featured, content: content, rows: 3)
                default: LargeLayout(item: featured, content: content, rows: 6)
                }
            } else {
                EmptyLayout()
            }
        }
        .containerBackground(for: .widget) { Background() }
    }
}

private struct Background: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shades = colorScheme == .dark ? (0.23, 0.12) : (1, 0.93)
        LinearGradient(
            colors: [Color(white: shades.0), Color(white: shades.1)], startPoint: .top, endPoint: .bottom
        )
    }
}

private let margin: CGFloat = 16

private struct SmallLayout: View {
    let item: WidgetContent.Item
    let isPlaying: Bool

    var body: some View {
        let button = PlayButton(item: item, isPlaying: isPlaying)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Cover(artwork: item.artwork, cornerRadius: 6)
                Spacer()
                Ribbon()
            }
            Spacer(minLength: 6)
            Titles(item: item, font: .footnote)
            Spacer(minLength: 6)
            button
        }
        .padding(margin)
        // Links do not work in this size, but the whole widget can be one.
        .widgetURL(WidgetPlaybackIntent.isAvailable ? nil : button.action.url)
    }
}

private struct MediumLayout: View {
    let item: WidgetContent.Item
    let isPlaying: Bool

    var body: some View {
        Featured(item: item, isPlaying: isPlaying, showsCaption: true)
            .padding(margin)
    }
}

private struct LargeLayout: View {
    let item: WidgetContent.Item
    let content: WidgetContent
    let rows: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Featured(item: item, isPlaying: content.isPlaying, showsCaption: false)
                .frame(height: 112)
                .padding(margin)
                .background(.primary.opacity(0.04))
            VStack(alignment: .leading, spacing: 8) {
                Caption(text: "Recently Played")
                // The space for all rows, so that a short list stays at the top.
                ForEach(0..<rows, id: \.self) { index in
                    Group {
                        if index < content.recent.count {
                            Row(item: content.recent[index])
                        } else {
                            Color.clear
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .padding(.horizontal, margin)
            .padding(.top, 12)
            .padding(.bottom, margin)
        }
    }
}

private struct EmptyLayout: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Ribbon()
            Spacer()
            Text("Nothing Played Yet").font(.headline)
            Text("Play something in Ephyra.").font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(margin)
    }
}

/// The current song next to its cover.
private struct Featured: View {
    let item: WidgetContent.Item
    let isPlaying: Bool
    let showsCaption: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            Cover(artwork: item.artwork, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 0) {
                if showsCaption { Caption(text: isPlaying ? "Now Playing" : "Recently Played").padding(.bottom, 2) }
                Titles(item: item, font: .callout)
                PlayButton(item: item, isPlaying: isPlaying).padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { Ribbon() }
    }
}

/// An album from before.
private struct Row: View {
    let item: WidgetContent.Item

    var body: some View {
        HStack(spacing: 12) {
            Cover(artwork: item.artwork, cornerRadius: 6)
                .frame(maxHeight: 54)
            // A long title takes the place of the artist.
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title).lineLimit(1)
                    if let subtitle = item.subtitle {
                        Text(subtitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                    }
                }
                Text(item.title).lineLimit(2)
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            ActionButton(action: .play(item.music)) {
                Image(systemName: "play.fill")
                    .font(.footnote)
                    .frame(width: 30, height: 30)
                    .background(.primary.opacity(0.1), in: .circle)
            }
            .accessibilityLabel("Play \(item.title)")
        }
    }
}

private struct Titles: View {
    let item: WidgetContent.Item
    let font: Font

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.title).fontWeight(.semibold)
            if let subtitle = item.subtitle { Text(subtitle).foregroundStyle(.secondary) }
        }
        .font(font)
        .lineLimit(1)
    }
}

private struct Caption: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .textCase(.uppercase)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

private struct PlayButton: View {
    let item: WidgetContent.Item
    let isPlaying: Bool

    var action: WidgetAction { isPlaying ? .pause : .play(item.music) }

    var body: some View {
        ActionButton(action: action) {
            HStack(spacing: 6) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill").imageScale(.small)
                Text(isPlaying ? "Pause" : "Play")
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: 29)
            .background(.primary.opacity(0.1), in: .capsule)
        }
    }
}

private struct ActionButton<Label: View>: View {
    let action: WidgetAction
    @ViewBuilder let label: Label

    var body: some View {
        if WidgetPlaybackIntent.isAvailable {
            Button(intent: WidgetPlaybackIntent(action)) { label }.buttonStyle(.plain)
        } else {
            Link(destination: action.url) { label }.tint(Color.primary)
        }
    }
}

/// Square, as large as its height allows.
private struct Cover: View {
    let artwork: Artwork?
    let cornerRadius: CGFloat

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let artwork, let file = WidgetStore.shared?.artworkFile(for: artwork),
                   let image = UIImage(contentsOfFile: file.path) {
                    Image(uiImage: image)
                        .resizable()
                        .widgetAccentedRenderingMode(.fullColor)
                        .scaledToFill()
                } else {
                    ZStack {
                        Rectangle().fill(.quaternary)
                        Image(systemName: "music.note").foregroundStyle(.secondary)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
    }
}

/// The ribbon of the app's icon, in one color.
private struct Ribbon: View {
    var body: some View {
        RibbonShape()
            .stroke(style: StrokeStyle(lineWidth: 146 * RibbonShape.scale, lineCap: .round))
            .frame(width: 776 * RibbonShape.scale, height: 720 * RibbonShape.scale)
            .widgetAccentable()
            .accessibilityHidden(true)
    }
}

private struct RibbonShape: Shape {
    /// From the size of the icon, in `AppIcon.svg`.
    static let scale: CGFloat = 20.0 / 776

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 190, y: 668))
        path.addCurve(
            to: CGPoint(x: 762, y: 400), control1: CGPoint(x: 420, y: 668), control2: CGPoint(x: 762, y: 566)
        )
        path.addCurve(
            to: CGPoint(x: 572, y: 226), control1: CGPoint(x: 762, y: 292), control2: CGPoint(x: 676, y: 226)
        )
        path.addCurve(
            to: CGPoint(x: 324, y: 520), control1: CGPoint(x: 420, y: 226), control2: CGPoint(x: 324, y: 356)
        )
        path.addCurve(
            to: CGPoint(x: 580, y: 800), control1: CGPoint(x: 324, y: 690), control2: CGPoint(x: 428, y: 800)
        )
        path.addCurve(
            to: CGPoint(x: 820, y: 690), control1: CGPoint(x: 684, y: 800), control2: CGPoint(x: 764, y: 756)
        )
        // The ribbon starts at 117, 153, counting its width.
        return path.applying(CGAffineTransform(translationX: -117, y: -153))
            .applying(CGAffineTransform(scaleX: Self.scale, y: Self.scale))
    }
}
