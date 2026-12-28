import EphyraCore
import SwiftUI

/// Lyrics that follow the song, word by word if their times are known. Tapping a line jumps to it.
struct LyricsView: View {
    let song: SongLyrics
    /// For a wide screen.
    var isLarge = false

    @Environment(Player.self) private var player
    @Environment(AppSettings.self) private var settings
    @ScaledMetric(relativeTo: .largeTitle) private var largeSize: CGFloat = 44
    /// The line that started last.
    @State private var current: Int?
    /// All lines being sung.
    @State private var active: Set<Int> = []
    /// Scrolling by hand, so the song should not move the lyrics.
    @State private var isBrowsing = false
    @State private var isResting = true

    var body: some View {
        Group {
            if let lyrics = song.lyrics {
                list(lyrics)
                    // Better lyrics have other lines, so they start over.
                    .id(lyrics.source)
                    .transition(.opacity)
            } else if let failure = song.failure, let message = errorMessage(for: failure) {
                ContentUnavailableView(
                    "Could Not Load Lyrics", systemImage: "exclamationmark.triangle", description: Text(message)
                )
            } else {
                // The player leaves this page if there are none.
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .animation(Motion.tap, value: song.lyrics?.source)
        .onChange(of: song.lyrics, initial: true) { _, lyrics in
            if let lyrics { follow(lyrics) }
        }
        .onChange(of: player.current?.id) { isBrowsing = false }
        .task(id: player.isPlaying) {
            // The player reports its position only twice a second, which is too late for a new line.
            while player.isPlaying, !Task.isCancelled {
                if let lyrics = song.lyrics { follow(lyrics) }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        // Also while paused.
        .onChange(of: player.position) {
            if let lyrics = song.lyrics { follow(lyrics) }
        }
    }

    private var spacing: CGFloat { isLarge ? 36 : 20 }

    private func follow(_ lyrics: Lyrics) {
        // Right after a jump, the audio itself is not there yet.
        let time = player.exactPosition
        let newCurrent = lyrics.currentLine(at: time), newActive = lyrics.activeLines(at: time)
        if newCurrent != current { current = newCurrent }
        if newActive != active { active = newActive }
    }

    private func list(_ lyrics: Lyrics) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: lyrics.isTimed ? spacing : 12) {
                    ForEach(lyrics.lines.indices, id: \.self) { index in
                        if lyrics.lines[index].isPause, lyrics.isTimed {
                            pause(index, of: lyrics)
                        } else {
                            line(index, of: lyrics)
                        }
                    }
                    if let website = lyrics.source.website {
                        Link("Lyrics from \(lyrics.source.name)", destination: website)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.top, 12)
                    }
                }
                .font(!lyrics.isTimed ? .title2.bold() : isLarge ? .system(size: largeSize, weight: .bold) : .largeTitle.bold())
                .padding(.top, 40)
                // Room for the last line to move up as well.
                .padding(.bottom, lyrics.isTimed ? 240 : 80)
                .animation(Motion.tap, value: active)
                .animation(Motion.tap, value: isBrowsing)
            }
            .scrollIndicators(.hidden)
            .fadingEdges(top: 30, bottom: 80)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { isBrowsing = true }
                isResting = phase == .idle
            }
            .task(id: isBrowsing && isResting) {
                // Follows the song again a moment after the last touch.
                guard isBrowsing, isResting, (try? await Task.sleep(for: .seconds(3))) != nil else { return }
                isBrowsing = false
            }
            .onChange(of: isBrowsing ? nil : current, initial: true) { _, line in
                guard let line else { return }
                withAnimation(Motion.tap) { scroll.scrollTo(line, anchor: UnitPoint(x: 0, y: 0.25)) }
            }
        }
    }

    /// Takes up room only during the silence, so the lines around it move apart and together again.
    private func pause(_ index: Int, of lyrics: Lyrics) -> some View {
        let line = lyrics.lines[index]
        let isActive = active.contains(index)
        return PauseDots(line: line, isActive: isActive, isPlaying: player.isPlaying)
            .frame(maxWidth: .infinity, alignment: line.isTrailing ? .trailing : .leading)
            .frame(height: isActive ? 44 : 0)
            .padding(.bottom, isActive ? 0 : -spacing)
            .opacity(isActive ? 1 : 0)
            .accessibilityElement()
            .accessibilityLabel("Instrumental")
            .accessibilityHidden(!isActive)
    }

    private func line(_ index: Int, of lyrics: Lyrics) -> some View {
        let line = lyrics.lines[index]
        let isActive = !lyrics.isTimed || active.contains(index)
        // Lines are sharper the closer they are, and all sharp while scrolling by hand.
        let distance = isActive ? 0 : max(abs(index - (current ?? -1)), 1)
        return Button {
            guard let start = line.start else { return }
            isBrowsing = false
            player.seek(to: start)
        } label: {
            LyricLineView(
                line: line, isActive: isActive, isPlaying: player.isPlaying, restingOpacity: isBrowsing ? 0.5 : 0.25
            )
            // Leaves the other side free if singers have one each.
            .padding(line.isTrailing ? .leading : .trailing, lyrics.hasSides ? 48 : 0)
            .frame(maxWidth: .infinity, alignment: line.isTrailing ? .trailing : .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .blur(radius: isBrowsing || !settings.blursLyrics ? 0 : min(CGFloat(distance) * 1.5, 5))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(lyrics.isTimed && isActive ? .isSelected : [])
    }
}

/// A line with its background vocals below.
private struct LyricLineView: View {
    let line: LyricLine
    let isActive: Bool
    let isPlaying: Bool
    /// Of a line that is not being sung.
    let restingOpacity: Double

    var body: some View {
        VStack(alignment: line.isTrailing ? .trailing : .leading, spacing: 4) {
            if line.words.isEmpty {
                Text(line.text)
                    .opacity(isActive ? 1 : restingOpacity)
            } else {
                SungText(words: line.words, isActive: isActive, isPlaying: isPlaying, restingOpacity: restingOpacity)
            }
            if !line.background.isEmpty {
                SungText(
                    words: line.background, isActive: isActive, isPlaying: isPlaying, restingOpacity: restingOpacity
                )
                .font(.title3.bold())
                .opacity(0.8)
            }
        }
        .multilineTextAlignment(line.isTrailing ? .trailing : .leading)
    }
}

/// Three dots that light up and rise one after the other until the singing goes on.
private struct PauseDots: View {
    let line: LyricLine
    let isActive: Bool
    let isPlaying: Bool

    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let size: CGFloat = 13
    /// Seconds for one breath, and for leaving at the end.
    private static let breath = 4.0, exit = 0.7

    var body: some View {
        TimelineView(.animation(paused: !isActive || !isPlaying)) { _ in
            let time = player.exactPosition
            let start = line.start ?? 0, end = line.end ?? 0
            // The last dot is full just before the dots leave.
            let filled = min(line.pauseProgress(at: time) * (end - start) / max(end - start - Self.exit, 1), 1) * 3
            let leaving = min(max((time - end + Self.exit) / Self.exit, 0), 1)
            HStack(spacing: 9) {
                ForEach(0..<3, id: \.self) { dot in
                    let light = smooth(filled - Double(dot))
                    Circle()
                        .frame(width: Self.size, height: Self.size)
                        .opacity(0.25 + 0.75 * light)
                        .offset(y: reduceMotion ? 0 : 3 - 6 * light)
                }
            }
            .scaleEffect(
                reduceMotion ? 1 : scale(after: time - start, leaving: leaving),
                anchor: line.isTrailing ? .trailing : .leading
            )
            .opacity(1 - smooth(leaving * 2 - 1))
        }
    }

    /// Breathes slowly, then swells once more before it shrinks away.
    private func scale(after seconds: Double, leaving: Double) -> Double {
        let breathing = 1 + 0.08 * sin(seconds / Self.breath * 2 * .pi) * (1 - leaving)
        let swelling = leaving < 0.5 ? 0.2 * smooth(leaving * 2) : 0.2 - 0.9 * smooth(leaving * 2 - 1)
        return breathing + swelling
    }

    /// Eases in and out between 0 and 1.
    private func smooth(_ value: Double) -> Double {
        let value = min(max(value, 0), 1)
        return value * value * (3 - 2 * value)
    }
}

/// Words that fill up as they are sung.
private struct SungText: View {
    let words: [LyricWord]
    let isActive: Bool
    let isPlaying: Bool
    let restingOpacity: Double

    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let text = text
        TimelineView(.animation(paused: !isActive || !isPlaying)) { _ in
            text.textRenderer(SungTextRenderer(
                words: words, time: player.exactPosition, rise: reduceMotion ? 0 : 2,
                activity: isActive ? 1 : 0, restingOpacity: restingOpacity
            ))
        }
    }

    /// One text, so that lines break as usual, with the number of its word on every part.
    private var text: Text {
        words.indices.reduce(Text(verbatim: "")) { text, index in
            Text("\(text)\(Text(verbatim: words[index].text).customAttribute(WordIndex(value: index)))")
        }
    }
}

private struct WordIndex: TextAttribute {
    let value: Int
}

private struct SungTextRenderer: TextRenderer {
    let words: [LyricWord]
    let time: Double
    /// How far a sung word moves up, in points.
    let rise: CGFloat
    /// From 0, at rest, to 1, being sung.
    var activity: Double
    var restingOpacity: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(activity, restingOpacity) }
        set { (activity, restingOpacity) = (newValue.first, newValue.second) }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let waiting = restingOpacity + (0.35 - restingOpacity) * activity
        let sung = restingOpacity + (1 - restingOpacity) * activity
        for line in layout {
            for run in line {
                let word = run[WordIndex.self].map { words[$0.value] }
                let progress = word?.progress(at: time) ?? 1
                var context = context
                context.translateBy(x: 0, y: -rise * progress * activity)
                if progress <= 0 || progress >= 1 {
                    context.opacity = progress >= 1 ? sung : waiting
                    context.draw(run)
                } else {
                    // Room for letters that reach outside of their place.
                    let bounds = run.typographicBounds.rect.insetBy(dx: -4, dy: -8)
                    let isLeftToRight = run.layoutDirection == .leftToRight
                    context.clipToLayer { mask in
                        // A soft edge that starts before the word and ends after it.
                        let edge = 0.25
                        let end = progress * (1 + edge)
                        mask.fill(Path(bounds), with: .linearGradient(
                            Gradient(stops: [
                                .init(color: .black.opacity(sung), location: max(end - edge, 0)),
                                .init(color: .black.opacity(waiting), location: min(end, 1)),
                            ]),
                            startPoint: CGPoint(x: isLeftToRight ? bounds.minX : bounds.maxX, y: 0),
                            endPoint: CGPoint(x: isLeftToRight ? bounds.maxX : bounds.minX, y: 0)
                        ))
                    }
                    context.draw(run)
                }
            }
        }
    }
}
