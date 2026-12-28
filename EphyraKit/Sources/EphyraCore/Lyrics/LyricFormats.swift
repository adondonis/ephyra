import Foundation

/// Reads the simpler lyrics formats.
enum LyricFormats {
    static func plain(_ text: String) -> [LyricLine] {
        text.split(whereSeparator: \.isNewline)
            .map { LyricLine(text: $0.trimmingCharacters(in: .whitespaces), start: nil) }
            .filter { !$0.text.isEmpty }
    }

    /// `[01:02.34]Text`, with `<01:02.34>` before each word in the enhanced form.
    static func lrc(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for row in text.split(whereSeparator: \.isNewline) {
            var rest = row.drop(while: \.isWhitespace)
            var starts: [Double] = []
            while let stamp = rest.prefixMatch(of: /\[(\d+):(\d+(?:[.:]\d+)?)\]\s*/) {
                if let time = seconds(stamp.1, stamp.2) { starts.append(time) }
                rest = rest[stamp.range.upperBound...]
            }
            guard let first = starts.first else { continue }
            let words = words(in: rest, after: first)
            let text = words.isEmpty ? rest.trimmingCharacters(in: .whitespaces) : words.map(\.text).joined()
            for start in starts {
                // A repeated line has its words at the same distance.
                let moved = words.map {
                    LyricWord(text: $0.text, start: $0.start + start - first, end: $0.end + start - first)
                }
                lines.append(LyricLine(text: text, start: start, words: moved))
            }
        }
        return lines.completed()
    }

    private static func words(in text: Substring, after lineStart: Double) -> [LyricWord] {
        let stamps = text.matches(of: /<(\d+):(\d+(?:[.:]\d+)?)>/)
        guard !stamps.isEmpty else { return [] }
        var words: [LyricWord] = []
        let before = text[..<stamps[0].range.lowerBound]
        if before.contains(where: { !$0.isWhitespace }) {
            words.append(LyricWord(text: String(before), start: lineStart, end: lineStart))
        }
        for (index, stamp) in stamps.enumerated() {
            guard let time = seconds(stamp.1, stamp.2) else { continue }
            if let last = words.last, last.end <= last.start { words[words.count - 1].end = time }
            let end = index + 1 < stamps.count ? stamps[index + 1].range.lowerBound : text.endIndex
            let part = text[stamp.range.upperBound..<end]
            // A space in front belongs to the word before.
            if part.first?.isWhitespace == true, words.last?.text.last?.isWhitespace == false {
                words[words.count - 1].text += " "
            }
            let word = part.drop(while: \.isWhitespace)
            if !word.isEmpty { words.append(LyricWord(text: String(word), start: time, end: time)) }
        }
        while words.last?.text.last?.isWhitespace == true { words[words.count - 1].text.removeLast() }
        return words
    }

    private static func seconds(_ minutes: Substring, _ seconds: Substring) -> Double? {
        guard let minutes = Double(minutes), let seconds = Double(seconds.replacing(":", with: ".")) else { return nil }
        return minutes * 60 + seconds
    }

    /// NetEase's words: `[start,length](start,length,0)Word (start,length,0)word`, in milliseconds.
    static func yrc(_ text: String) -> [LyricLine] {
        text.split(whereSeparator: \.isNewline).compactMap { row -> LyricLine? in
            guard let head = row.prefixMatch(of: /\[(\d+),(\d+)\]/),
                  let start = Double(head.1), let length = Double(head.2) else { return nil }
            let rest = row[head.range.upperBound...]
            let stamps = rest.matches(of: /\((\d+),(\d+),\d+\)/)
            var words: [LyricWord] = []
            for (index, stamp) in stamps.enumerated() {
                guard let start = Double(stamp.1), let length = Double(stamp.2) else { continue }
                let end = index + 1 < stamps.count ? stamps[index + 1].range.lowerBound : rest.endIndex
                let text = String(rest[stamp.range.upperBound..<end])
                if !text.isEmpty {
                    words.append(LyricWord(text: text, start: start / 1000, end: (start + length) / 1000))
                }
            }
            while words.last?.text.last?.isWhitespace == true { words[words.count - 1].text.removeLast() }
            words.removeAll { $0.text.isEmpty }
            guard !words.isEmpty else { return nil }
            return LyricLine(
                text: words.map(\.text).joined(), start: start / 1000, end: (start + length) / 1000, words: words
            )
        }.completed()
    }

    /// The `lines` of LRCLIB's Lyricsfile. This is YAML, but always written in the same simple shape.
    static func lyricsfile(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var isInLines = false
        var lineIndent: Int?
        var isWord = false
        for row in text.split(whereSeparator: \.isNewline) {
            let indent = row.prefix { $0 == " " }.count
            let content = row.dropFirst(indent)
            if indent == 0, !content.hasPrefix("-") {
                isInLines = content.hasPrefix("lines:")
                continue
            }
            guard isInLines else { continue }
            if content.hasPrefix("- ") {
                lineIndent = lineIndent ?? indent
                isWord = indent > lineIndent!
                if isWord {
                    guard !lines.isEmpty else { continue }
                    lines[lines.count - 1].words.append(LyricWord(text: "", start: 0, end: 0))
                } else {
                    lines.append(LyricLine(text: "", start: nil))
                }
            }
            let field = content.hasPrefix("- ") ? content.dropFirst(2) : content
            guard !lines.isEmpty, let colon = field.firstIndex(of: ":") else { continue }
            // Fields of a line can follow its words.
            if !content.hasPrefix("- "), indent <= lineIndent! + 2 { isWord = false }
            let value = field[field.index(after: colon)...].drop { $0 == " " }
            let last = lines.count - 1, word = lines[last].words.count - 1
            switch field[..<colon] {
            case "text":
                if isWord { lines[last].words[word].text = scalar(value) } else { lines[last].text = scalar(value) }
            case "start_ms":
                guard let time = Double(value).map({ $0 / 1000 }) else { continue }
                if isWord {
                    lines[last].words[word].start = time
                    lines[last].words[word].end = max(lines[last].words[word].end, time)
                } else {
                    lines[last].start = time
                }
            case "end_ms":
                guard let time = Double(value).map({ $0 / 1000 }) else { continue }
                if isWord { lines[last].words[word].end = time } else { lines[last].end = time }
            default: break
            }
        }
        for index in lines.indices {
            lines[index].text = lines[index].text.trimmingCharacters(in: .whitespaces)
            lines[index].words.removeAll { $0.text.isEmpty }
            let count = lines[index].words.count
            if count > 0 {
                while lines[index].words[count - 1].text.last?.isWhitespace == true {
                    lines[index].words[count - 1].text.removeLast()
                }
                lines[index].text = lines[index].words.map(\.text).joined()
            }
        }
        return lines.completed()
    }

    /// A YAML text: bare, in single quotes, or in double quotes with escapes.
    private static func scalar(_ value: Substring) -> String {
        if value.count >= 2, value.first == "'", value.last == "'" {
            return String(value.dropFirst().dropLast().replacing("''", with: "'"))
        }
        if value.count >= 2, value.first == "\"", value.last == "\"" {
            return (try? JSONDecoder().decode(String.self, from: Data(value.utf8))) ?? String(value.dropFirst().dropLast())
        }
        return String(value)
    }
}
