import Foundation

/// Formatting within a text block. Whatever cannot be interpreted stays as text.
struct InlineMarkdown {
    /// Target and label of a link. nil leaves only the label.
    var link: (String, RichText) -> RichText
    var wikiLink: (_ target: String, _ alias: String?, _ isEmbed: Bool) -> RichText
    var image: (_ target: String, _ alt: String) -> RichText

    func parse(_ text: String) -> RichText {
        // Very long paragraphs stay plain; searching for closing marks would be too slow.
        guard text.utf16.count <= 100_000 else { return RichText(text) }
        return parse(Array(text)[...], depth: 0, Budget(100_000 + 64 * text.utf16.count))
    }

    /// Steps left for finding closing marks. Text full of unclosed marks would otherwise be searched to the end again and again.
    private final class Budget {
        private var steps: Int
        var isUsedUp: Bool { steps <= 0 }
        init(_ steps: Int) { self.steps = steps }
        func use(_ count: Int) { steps -= count }
    }

    private func parse(_ input: ArraySlice<Character>, depth: Int, _ budget: Budget) -> RichText {
        guard depth < 12 else { return RichText(String(input)) }
        var parts: [RichText] = []
        var plain = ""
        func flush() {
            if !plain.isEmpty { parts.append(RichText(plain)) }
            plain = ""
        }
        func add(_ content: RichText) {
            flush()
            parts.append(content)
        }
        func styled(_ range: Range<Int>, _ styles: [TextStyle]) -> RichText {
            var content = parse(input[range], depth: depth + 1, budget)
            for style in styles where content.length > 0 { content = content.setting(style, in: 0..<content.length) }
            return content
        }
        func starts(_ token: String, at index: Int) -> Bool { input[index...].starts(with: token) }
        let end = input.endIndex
        var index = input.startIndex

        while index < end {
            let character = input[index]
            if character == "\\", index + 1 < end, input[index + 1].isASCII, input[index + 1].isPunctuation || input[index + 1].isSymbol {
                plain.append(input[index + 1])
                index += 2
                continue
            }
            if character == "`" {
                let count = input[index...].prefix { $0 == "`" }.count
                if let close = Self.codeEnd(input, from: index + count, ticks: count, budget) {
                    var code = String(input[(index + count)..<close])
                    if code.count > 2, code.hasPrefix(" "), code.hasSuffix(" ") { code = String(code.dropFirst().dropLast()) }
                    add(RichText(code).setting(.code, in: 0..<(code as NSString).length))
                    index = close + count
                } else {
                    plain += String(repeating: "`", count: count)
                    index += count
                }
                continue
            }
            let isEmbed = character == "!"
            if starts(isEmbed ? "![[" : "[[", at: index) {
                let start = index + (isEmbed ? 3 : 2)
                if let close = Self.find("]]", in: input, from: start, budget), close > start, !input[start..<close].contains("\n") {
                    let pieces = String(input[start..<close]).split(separator: "|", maxSplits: 1).map(String.init)
                    if let target = pieces.first {
                        add(wikiLink(target, pieces.count > 1 ? pieces[1] : nil, isEmbed))
                        index = close + 2
                        continue
                    }
                }
            }
            if character == "[" || starts("![", at: index), let found = Self.linkParts(input, from: index + (isEmbed ? 2 : 1), budget) {
                add(isEmbed
                    ? image(found.target, String(input[found.label]))
                    : link(found.target, parse(input[found.label], depth: depth + 1, budget)))
                index = found.end
                continue
            }
            if character == "<" {
                if let close = Self.find(">", in: input, from: index, budget) {
                    let tag = String(input[(index + 1)..<close])
                    let name = tag.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " /"))
                    if name == "br" {
                        plain.append("\n")
                        index = close + 1
                        continue
                    }
                    if name == "u", let last = Self.find("</u>", in: input, from: close + 1, budget) {
                        add(styled((close + 1)..<last, [.underline]))
                        index = last + 4
                        continue
                    }
                    if Self.isWebAddress(tag) {
                        add(link(tag, RichText(tag)))
                        index = close + 1
                        continue
                    }
                }
            }
            if character == "h", starts("http://", at: index) || starts("https://", at: index),
               index == input.startIndex || !input[index - 1].isLetter, !budget.isUsedUp {
                var address = String(input[index...].prefix { !$0.isWhitespace && !"<>\"|".contains($0) })
                budget.use(address.count)
                while let last = address.last, ".,;:!?*_~'\"".contains(last) || (last == ")" && !address.contains("(")) { address.removeLast() }
                if Self.isWebAddress(address) {
                    add(link(address, RichText(address)))
                    index += address.count
                    continue
                }
            }
            if let (token, styles) = Self.delimiters.first(where: { starts($0.0, at: index) }) {
                let start = index + token.count
                let isWordInside = token.first == "_" && index > input.startIndex && (input[index - 1].isLetter || input[index - 1].isNumber)
                if start < end, !input[start].isWhitespace, !isWordInside, let close = Self.closing(token, in: input, from: start, budget) {
                    add(styled(start..<close, styles))
                    index = close + token.count
                } else {
                    plain += token
                    index = start
                }
                continue
            }
            plain.append(character)
            index += 1
        }
        flush()
        return parts.count == 1 ? parts[0] : Self.joined(parts)
    }

    private static let delimiters: [(String, [TextStyle])] = [
        ("***", [.bold, .italic]), ("___", [.bold, .italic]), ("**", [.bold]), ("__", [.bold]), ("~~", [.strikethrough]),
        ("*", [.italic]), ("_", [.italic]),
    ]

    /// In one go, because RichText would otherwise sort again for every piece.
    private static func joined(_ parts: [RichText]) -> RichText {
        var text = "", marks: [TextMark] = [], offset = 0
        for part in parts {
            text += part.text
            marks += part.marks.map { TextMark(start: $0.start + offset, length: $0.length, style: $0.style, value: $0.value) }
            offset += part.length
        }
        return RichText(text, marks: marks)
    }

    static func isWebAddress(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text), let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "mailto" || (["http", "https"].contains(scheme) && url.host()?.isEmpty == false)
    }

    private static func find(_ token: String, in input: ArraySlice<Character>, from start: Int, _ budget: Budget) -> Int? {
        guard let first = token.first, !budget.isUsedUp else { return nil }
        var index = start
        while index < input.endIndex, let next = input[index...].firstIndex(of: first) {
            if input[next...].starts(with: token) {
                budget.use(next - start)
                return next
            }
            index = next + 1
        }
        budget.use(input.endIndex - start)
        return nil
    }

    private static func codeEnd(_ input: ArraySlice<Character>, from start: Int, ticks: Int, _ budget: Budget) -> Int? {
        guard !budget.isUsedUp else { return nil }
        var index = start
        defer { budget.use(index - start) }
        while index < input.endIndex, let next = input[index...].firstIndex(of: "`") {
            let count = input[next...].prefix { $0 == "`" }.count
            index = next + count
            if count == ticks { return next }
        }
        index = input.endIndex
        return nil
    }

    /// Closing mark of an emphasis, without code and without longer runs of the same character.
    private static func closing(_ token: String, in input: ArraySlice<Character>, from start: Int, _ budget: Budget) -> Int? {
        guard let mark = token.first, !budget.isUsedUp else { return nil }
        var index = start
        defer { budget.use(index - start) }
        while index < input.endIndex {
            let character = input[index]
            if character == "\\" { index += 2; continue }
            if character == "`" {
                let count = input[index...].prefix { $0 == "`" }.count
                index = codeEnd(input, from: index + count, ticks: count, budget).map { $0 + count } ?? index + count
                continue
            }
            guard character == mark else { index += 1; continue }
            let count = input[index...].prefix { $0 == mark }.count
            let after = index + count
            let isWordInside = mark == "_" && after < input.endIndex && (input[after].isLetter || input[after].isNumber)
            // "**a *b***" ends with the rest of the run.
            if !input[index - 1].isWhitespace, !isWordInside, count == token.count || count == 3 && token.count < 3, index > start {
                return after - token.count
            }
            index = after
        }
        return nil
    }

    /// Reads "label](target)" starting at the label.
    private static func linkParts(
        _ input: ArraySlice<Character>, from start: Int, _ budget: Budget
    ) -> (label: Range<Int>, target: String, end: Int)? {
        guard !budget.isUsedUp else { return nil }
        var depth = 1, index = start
        while index < input.endIndex {
            switch input[index] {
            case "\\": index += 1
            case "[": depth += 1
            case "]": depth -= 1
            default: break
            }
            if depth == 0 { break }
            index += 1
        }
        budget.use(index - start)
        guard depth == 0, index + 1 < input.endIndex, input[index + 1] == "(" else { return nil }
        let label = start..<index
        var position = index + 2
        if position < input.endIndex, input[position] == "<" {
            guard let close = find(">", in: input, from: position, budget), close + 1 < input.endIndex, input[close + 1] == ")" else { return nil }
            return (label, String(input[(position + 1)..<close]), close + 2)
        }
        let first = position
        defer { budget.use(position - first) }
        var parentheses = 1
        while position < input.endIndex {
            if input[position] == "(" { parentheses += 1 }
            if input[position] == ")" { parentheses -= 1 }
            if parentheses == 0 { break }
            if input[position] == "\n" { return nil }
            position += 1
        }
        guard parentheses == 0 else { return nil }
        var target = String(input[first..<position]).trimmingCharacters(in: .whitespaces)
        // A title in quotes is not part of the address.
        if target.hasSuffix("\""), let quote = target.range(of: " \"") { target = String(target[..<quote.lowerBound]) }
        return target.isEmpty ? nil : (label, target, position + 1)
    }
}
