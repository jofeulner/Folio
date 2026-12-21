import Foundation

/// Formatierung innerhalb eines Textblocks. Was sich nicht deuten lässt, bleibt als Text stehen.
struct InlineMarkdown {
    /// Ziel und Beschriftung eines Links. nil lässt nur die Beschriftung übrig.
    var link: (String, RichText) -> RichText
    var wikiLink: (_ target: String, _ alias: String?, _ isEmbed: Bool) -> RichText
    var image: (_ target: String, _ alt: String) -> RichText

    func parse(_ text: String) -> RichText {
        // Sehr lange Absätze bleiben schlicht, die Suche nach Gegenstücken wäre zu langsam.
        guard text.utf16.count <= 100_000 else { return RichText(text) }
        return parse(Array(text)[...], depth: 0)
    }

    private func parse(_ input: ArraySlice<Character>, depth: Int) -> RichText {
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
            var content = parse(input[range], depth: depth + 1)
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
                if let close = Self.codeEnd(input, from: index + count, ticks: count) {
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
                if let close = Self.find("]]", in: input, from: start), close > start, !input[start..<close].contains("\n") {
                    let pieces = String(input[start..<close]).split(separator: "|", maxSplits: 1).map(String.init)
                    if let target = pieces.first {
                        add(wikiLink(target, pieces.count > 1 ? pieces[1] : nil, isEmbed))
                        index = close + 2
                        continue
                    }
                }
            }
            if character == "[" || starts("![", at: index), let found = Self.linkParts(input, from: index + (isEmbed ? 2 : 1)) {
                add(isEmbed
                    ? image(found.target, String(input[found.label]))
                    : link(found.target, parse(input[found.label], depth: depth + 1)))
                index = found.end
                continue
            }
            if character == "<" {
                if let close = input[index...].firstIndex(of: ">") {
                    let tag = String(input[(index + 1)..<close])
                    let name = tag.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " /"))
                    if name == "br" {
                        plain.append("\n")
                        index = close + 1
                        continue
                    }
                    if name == "u", let last = Self.find("</u>", in: input, from: close + 1) {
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
               index == input.startIndex || !input[index - 1].isLetter {
                var address = String(input[index...].prefix { !$0.isWhitespace && !"<>\"|".contains($0) })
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
                if start < end, !input[start].isWhitespace, !isWordInside, let close = Self.closing(token, in: input, from: start) {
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

    /// In einem Zug, weil RichText sonst für jedes Stück neu sortiert.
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

    private static func find(_ token: String, in input: ArraySlice<Character>, from start: Int) -> Int? {
        guard let first = token.first else { return nil }
        var index = start
        while index < input.endIndex, let next = input[index...].firstIndex(of: first) {
            if input[next...].starts(with: token) { return next }
            index = next + 1
        }
        return nil
    }

    private static func codeEnd(_ input: ArraySlice<Character>, from start: Int, ticks: Int) -> Int? {
        var index = start
        while index < input.endIndex, let next = input[index...].firstIndex(of: "`") {
            let count = input[next...].prefix { $0 == "`" }.count
            if count == ticks { return next }
            index = next + count
        }
        return nil
    }

    /// Gegenstück einer Hervorhebung, ohne Code und ohne längere Folgen desselben Zeichens.
    private static func closing(_ token: String, in input: ArraySlice<Character>, from start: Int) -> Int? {
        guard let mark = token.first else { return nil }
        var index = start
        while index < input.endIndex {
            let character = input[index]
            if character == "\\" { index += 2; continue }
            if character == "`" {
                let count = input[index...].prefix { $0 == "`" }.count
                index = codeEnd(input, from: index + count, ticks: count).map { $0 + count } ?? index + count
                continue
            }
            guard character == mark else { index += 1; continue }
            let count = input[index...].prefix { $0 == mark }.count
            let after = index + count
            let isWordInside = mark == "_" && after < input.endIndex && (input[after].isLetter || input[after].isNumber)
            // "**a *b***" endet mit dem Rest der Folge.
            if !input[index - 1].isWhitespace, !isWordInside, count == token.count || count == 3 && token.count < 3, index > start {
                return after - token.count
            }
            index = after
        }
        return nil
    }

    /// Liest "Beschriftung](Ziel)" ab der Beschriftung.
    private static func linkParts(_ input: ArraySlice<Character>, from start: Int) -> (label: Range<Int>, target: String, end: Int)? {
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
        guard depth == 0, index + 1 < input.endIndex, input[index + 1] == "(" else { return nil }
        let label = start..<index
        var position = index + 2
        if position < input.endIndex, input[position] == "<" {
            guard let close = input[position...].firstIndex(of: ">"), close + 1 < input.endIndex, input[close + 1] == ")" else { return nil }
            return (label, String(input[(position + 1)..<close]), close + 2)
        }
        let first = position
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
        // Ein Titel in Anführungszeichen gehört nicht zur Adresse.
        if target.hasSuffix("\""), let quote = target.range(of: " \"") { target = String(target[..<quote.lowerBound]) }
        return target.isEmpty ? nil : (label, target, position + 1)
    }
}
