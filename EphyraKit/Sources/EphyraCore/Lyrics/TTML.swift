import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Reads the lyrics of Better Lyrics and lrc.red: a `p` per line, a `span` per syllable, an agent per singer, and
/// the role `x-bg` for background vocals.
final class TTMLParser: NSObject, XMLParserDelegate {
    private struct Span {
        let start: Double?
        let end: Double?
        let isBackground: Bool
        /// Translations and the like.
        let isIgnored: Bool
        var text = ""
        var hasSpans = false
    }

    private var lines: [LyricLine] = []
    private var line: LyricLine?
    /// Text of the line that is in no span.
    private var looseText = ""
    private var spans: [Span] = []
    /// Agents that stand for several people at once.
    private var groups: Set<String> = []
    private var people: [String] = []

    /// Nil if this is not TTML.
    static func lines(in text: String) -> [LyricLine]? {
        let delegate = TTMLParser()
        let parser = XMLParser(data: Data(text.utf8))
        parser.delegate = delegate
        guard parser.parse() else { return nil }
        return delegate.placedLines().completed()
    }

    static func seconds(_ text: String?) -> Double? {
        guard var text else { return nil }
        if text.hasSuffix("s") { text.removeLast() }
        var seconds = 0.0
        for part in text.split(separator: ":", omittingEmptySubsequences: false) {
            guard let value = Double(part) else { return nil }
            seconds = seconds * 60 + value
        }
        return seconds
    }

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        let start = Self.seconds(attributes["begin"]), end = Self.seconds(attributes["end"])
        switch name {
        case "ttm:agent":
            guard let id = attributes["xml:id"] else { return }
            // By convention, v1000 is a group and v2000 is several people too.
            if attributes["type"] == "person" || attributes["type"] == "character" {
                people.append(id)
            } else {
                groups.insert(id)
            }
        case "p":
            line = LyricLine(text: "", start: start, end: end, singer: attributes["ttm:agent"])
            looseText = ""
            spans = []
        case "span" where line != nil:
            let role = attributes["ttm:role"]
            if !spans.isEmpty { spans[spans.count - 1].hasSpans = true }
            spans.append(Span(
                start: start, end: end, isBackground: role == "x-bg" || spans.last?.isBackground == true,
                isIgnored: role.map { $0 != "x-bg" } ?? false || spans.last?.isIgnored == true
            ))
        case "br" where line != nil:
            self.parser(parser, foundCharacters: " ")
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters text: String) {
        guard line != nil else { return }
        if let span = spans.last {
            guard !span.isIgnored else { return }
            if span.hasSpans {
                addSpace(text, toBackground: span.isBackground)
            } else {
                spans[spans.count - 1].text += text
            }
        } else if line?.words.isEmpty == false {
            addSpace(text, toBackground: false)
        } else {
            looseText += text
        }
    }

    /// Spaces stand between the syllables, and belong to the one before.
    private func addSpace(_ text: String, toBackground isBackground: Bool) {
        guard text.first?.isWhitespace == true, var line else { return }
        let words = isBackground ? \LyricLine.background : \LyricLine.words
        guard let last = line[keyPath: words].last, last.text.last?.isWhitespace == false else { return }
        line[keyPath: words][line[keyPath: words].count - 1].text += " "
        self.line = line
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "span":
            guard let span = spans.popLast(), !span.isIgnored, !span.hasSpans, !span.text.isEmpty else { return }
            guard let start = span.start ?? (span.isBackground ? line?.start : nil) else {
                looseText += span.text
                return
            }
            let word = LyricWord(text: span.text, start: start, end: span.end ?? line?.end ?? start)
            if span.isBackground { line?.background.append(word) } else { line?.words.append(word) }
        case "p":
            guard var line else { return }
            self.line = nil
            line.background = Self.withoutParentheses(line.background)
            if line.words.isEmpty {
                line.text = looseText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                if line.text.isEmpty { (line.words, line.background) = (line.background, []) }
            }
            line.words = Self.trimmed(line.words)
            if !line.words.isEmpty { line.text = line.words.map(\.text).joined() }
            line.start = line.start ?? line.words.first?.start
            if !line.text.isEmpty { lines.append(line) }
        default: break
        }
    }

    private static func trimmed(_ words: [LyricWord]) -> [LyricWord] {
        var words = words
        while let last = words.last, last.text.last?.isWhitespace == true { words[words.count - 1].text.removeLast() }
        return words.filter { !$0.text.isEmpty }
    }

    /// Their size and place already show that they are in the background.
    private static func withoutParentheses(_ words: [LyricWord]) -> [LyricWord] {
        var words = words
        for index in words.indices { words[index].text.removeAll { "()（）".contains($0) } }
        return trimmed(words)
    }

    /// Puts singers on two sides. With more than two, the side changes whenever another one takes over.
    private func placedLines() -> [LyricLine] {
        var lines = lines
        var last: (singer: String, isTrailing: Bool)?
        for index in lines.indices {
            guard let singer = lines[index].singer, !groups.contains(singer) else { continue }
            if let previous = last {
                if previous.singer != singer { last = (singer, !previous.isTrailing) }
            } else {
                last = (singer, (people.firstIndex(of: singer) ?? 0) % 2 == 1)
            }
            lines[index].isTrailing = last?.isTrailing ?? false
        }
        // A lone singer belongs on the usual side.
        if !lines.contains(where: { !$0.isTrailing }) {
            for index in lines.indices { lines[index].isTrailing = false }
        }
        return lines
    }
}
