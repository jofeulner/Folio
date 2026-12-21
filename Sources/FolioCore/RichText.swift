import Foundation

public enum BlockColor: String, Codable, Sendable, CaseIterable {
    case gray, brown, orange, yellow, green, blue, purple, pink, red
}

public enum TextStyle: String, Codable, Sendable, CaseIterable {
    case bold, italic, underline, strikethrough, code, link, color, background
}

/// Formatierter Bereich in UTF-16-Einheiten, passend zu NSRange.
public struct TextMark: Hashable, Codable, Sendable {
    public var start: Int
    public var length: Int
    public var style: TextStyle
    /// Adresse bei link, Farbname bei color und background.
    public var value: String?

    public var end: Int { start + length }

    public init(start: Int, length: Int, style: TextStyle, value: String? = nil) {
        self.start = start
        self.length = length
        self.style = style
        self.value = value
    }
}

/// Text mit Formatierung. Die Bereiche sind immer sortiert, zusammengefasst und gültig.
public struct RichText: Hashable, Sendable {
    public let text: String
    public let marks: [TextMark]

    public var length: Int { (text as NSString).length }

    public init(_ text: String = "", marks: [TextMark] = []) {
        self.text = text
        self.marks = marks.isEmpty ? [] : Self.normalized(marks, limit: (text as NSString).length)
    }

    private struct Kind: Hashable { let style: TextStyle; let value: String? }

    private static func normalized(_ marks: [TextMark], limit: Int) -> [TextMark] {
        var result: [TextMark] = []
        for (_, group) in Dictionary(grouping: marks, by: { Kind(style: $0.style, value: $0.value) }) {
            var current: TextMark?
            for mark in group.sorted(by: { $0.start < $1.start }) {
                let start = max(mark.start, 0), end = min(mark.end, limit)
                guard end > start else { continue }
                if let open = current, start <= open.end {
                    current?.length = max(open.end, end) - open.start
                } else {
                    if let current { result.append(current) }
                    current = TextMark(start: start, length: end - start, style: mark.style, value: mark.value)
                }
            }
            if let current { result.append(current) }
        }
        return result.sorted {
            ($0.start, $0.style.rawValue, $0.value ?? "") < ($1.start, $1.style.rawValue, $1.value ?? "")
        }
    }

    public func slice(_ range: Range<Int>) -> RichText {
        let lower = min(max(range.lowerBound, 0), length), upper = min(max(range.upperBound, lower), length)
        let part = (text as NSString).substring(with: NSRange(location: lower, length: upper - lower))
        return RichText(part, marks: marks.compactMap { mark in
            let start = max(mark.start, lower), end = min(mark.end, upper)
            guard end > start else { return nil }
            return TextMark(start: start - lower, length: end - start, style: mark.style, value: mark.value)
        })
    }

    public static func + (left: RichText, right: RichText) -> RichText {
        let offset = left.length
        return RichText(left.text + right.text, marks: left.marks + right.marks.map {
            TextMark(start: $0.start + offset, length: $0.length, style: $0.style, value: $0.value)
        })
    }

    /// Wahr, wenn der ganze Bereich den Stil trägt.
    public func covers(_ range: Range<Int>, with style: TextStyle, value: String? = nil) -> Bool {
        guard !range.isEmpty else { return false }
        var position = range.lowerBound
        for mark in marks where mark.style == style && (value == nil || mark.value == value) && mark.start <= position {
            position = max(position, mark.end)
        }
        return position >= range.upperBound
    }

    public func removing(_ style: TextStyle, in range: Range<Int>) -> RichText {
        RichText(text, marks: marks.flatMap { mark -> [TextMark] in
            guard mark.style == style, mark.start < range.upperBound, mark.end > range.lowerBound else { return [mark] }
            return [
                TextMark(start: mark.start, length: range.lowerBound - mark.start, style: style, value: mark.value),
                TextMark(start: range.upperBound, length: mark.end - range.upperBound, style: style, value: mark.value),
            ].filter { $0.length > 0 }
        })
    }

    public func setting(_ style: TextStyle, value: String? = nil, in range: Range<Int>) -> RichText {
        let mark = TextMark(start: range.lowerBound, length: range.count, style: style, value: value)
        return RichText(text, marks: removing(style, in: range).marks + [mark])
    }

    public func toggling(_ style: TextStyle, value: String? = nil, in range: Range<Int>) -> RichText {
        covers(range, with: style, value: value)
            ? removing(style, in: range)
            : setting(style, value: value, in: range)
    }
}
