import Foundation

/// Parses SubRip (.srt) and WebVTT (.vtt) subtitle text. Both formats are handled by
/// one tolerant parser: it looks for timing lines ("start --> end") and treats the
/// lines that follow, up to the next blank line, as the cue text. Anything it does not
/// understand (cue numbers, WEBVTT headers, NOTE/STYLE/REGION blocks, malformed blocks)
/// is skipped instead of raising an error.
enum SubtitleParser {

    static func parse(data: Data) -> [SubtitleCue] {
        parse(SubtitleTextDecoder.decode(data))
    }

    static func parse(_ text: String) -> [SubtitleCue] {
        var source = text
        if source.hasPrefix("\u{FEFF}") { source.removeFirst() }
        source = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = source.components(separatedBy: "\n")

        var found: [(start: Double, end: Double, text: String)] = []
        var index = 0
        while index < lines.count {
            guard let timing = parseTimingLine(lines[index]) else {
                index += 1
                continue
            }
            index += 1

            var body: [String] = []
            while index < lines.count {
                let line = lines[index]
                if line.trimmingCharacters(in: .whitespaces).isEmpty { break }
                // Tolerate files where the blank line between two cues is missing.
                if parseTimingLine(line) != nil { break }
                if isDigitsOnly(line), index + 1 < lines.count, parseTimingLine(lines[index + 1]) != nil { break }
                body.append(line)
                index += 1
            }

            let cleaned = sanitize(body.joined(separator: "\n"))
            if !cleaned.isEmpty {
                found.append((start: timing.start, end: timing.end, text: cleaned))
            }
        }

        let ordered = found.enumerated().sorted { lhs, rhs in
            if lhs.element.start != rhs.element.start { return lhs.element.start < rhs.element.start }
            return lhs.offset < rhs.offset
        }
        return ordered.enumerated().map { position, entry in
            SubtitleCue(id: position, start: entry.element.start, end: entry.element.end, text: entry.element.text)
        }
    }

    /// Parses "00:00:01,000 --> 00:00:02,500 optional settings".
    static func parseTimingLine(_ line: String) -> (start: Double, end: Double)? {
        guard let arrow = line.range(of: "-->") else { return nil }
        let left = String(line[line.startIndex..<arrow.lowerBound]).trimmingCharacters(in: .whitespaces)
        let rest = String(line[arrow.upperBound...]).trimmingCharacters(in: .whitespaces)
        // Anything after the end timestamp (SRT "X1:.. Y1:..", WebVTT "align:start") is ignored.
        let right = rest.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map { String($0) } ?? ""
        guard let start = timestamp(left), let end = timestamp(right), end >= start else { return nil }
        return (start: start, end: end)
    }

    /// Converts "HH:MM:SS,mmm", "HH:MM:SS.mmm" or WebVTT's short "MM:SS.mmm" to seconds.
    static func timestamp(_ raw: String) -> Double? {
        let value = raw
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        let parts = value.components(separatedBy: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        guard parts.allSatisfy({ isPlainNumber($0) }) else { return nil }
        guard let seconds = Double(parts[parts.count - 1]),
              let minutes = Double(parts[parts.count - 2]) else { return nil }
        let hours = parts.count == 3 ? (Double(parts[0]) ?? 0) : 0
        return hours * 3600 + minutes * 60 + seconds
    }

    /// Removes formatting markup but keeps the words, including text such as "x < y".
    static func sanitize(_ text: String) -> String {
        var result = text
        // ASS/SSA style override blocks that appear in some SRT files, e.g. {\an8}
        result = result.replacingOccurrences(of: "\\{\\\\[^}]*\\}", with: "", options: .regularExpression)
        // HTML and WebVTT tags: <i>, </b>, <font color="#ff0">, <c.yellow>, <v Roger>
        result = result.replacingOccurrences(of: "</?[A-Za-z][^>\\n]*>", with: "", options: .regularExpression)
        // WebVTT inline timestamp tags: <00:00:01.000>
        result = result.replacingOccurrences(of: "<\\d+:\\d{2}(:\\d{2})?[.,]\\d+>", with: "", options: .regularExpression)
        // Common character entities. "&amp;" goes last so "&amp;lt;" stays "&lt;".
        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&lrm;", ""), ("&rlm;", ""), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")
        ]
        for (entity, replacement) in entities {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        return result
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private static func isPlainNumber(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { ($0.value >= 48 && $0.value <= 57) || $0.value == 46 }
    }

    private static func isDigitsOnly(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && trimmed.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
    }
}

/// Turns the raw bytes of a subtitle file into text. Subtitle files found online are
/// often *not* UTF-8, especially for Cyrillic languages (Windows-1251).
enum SubtitleTextDecoder {

    static func decode(_ data: Data) -> String {
        let head = [UInt8](data.prefix(3))
        if head.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(decoding: data.dropFirst(3), as: UTF8.self)
        }
        if head.starts(with: [0xFF, 0xFE]) || head.starts(with: [0xFE, 0xFF]) {
            if var text = String(data: data, encoding: .utf16) {
                if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
                return text
            }
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        // Not valid UTF-8: try legacy 8-bit encodings.
        if let cyrillic = String(data: data, encoding: .windowsCP1251), looksCyrillic(cyrillic) {
            return cyrillic
        }
        if let western = String(data: data, encoding: .windowsCP1252) { return western }
        if let latin = String(data: data, encoding: .isoLatin1) { return latin }
        return String(decoding: data, as: UTF8.self)
    }

    private static func looksCyrillic(_ text: String) -> Bool {
        var letters = 0
        var cyrillic = 0
        for scalar in text.unicodeScalars where CharacterSet.letters.contains(scalar) {
            letters += 1
            if scalar.value >= 0x0400 && scalar.value <= 0x04FF { cyrillic += 1 }
        }
        return letters > 0 && Double(cyrillic) / Double(letters) > 0.5
    }
}
