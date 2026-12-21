import Foundation

/// Eine Markdown-Datei für den Import: Blöcke mit Formatierung, Bildern und Verschachtelung.
struct MarkdownDocument {
    let inline: InlineMarkdown
    /// Bilder, die beim Lesen des letzten Texts gefunden wurden.
    let takeImages: () -> [Block]

    /// Trennt den YAML-Kopf ab.
    static func splitFrontMatter(_ text: String) -> (title: String?, rest: String?, body: String) {
        let lines = text.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.dropFirst().firstIndex(where: { ["---", "..."].contains($0.trimmingCharacters(in: .whitespaces)) }),
              lines[1..<end].contains(where: { $0.contains(":") }) else { return (nil, nil, text) }
        var title: String?
        let rest = lines[1..<end].filter { line in
            guard title == nil, line.hasPrefix("title:") else { return true }
            let value = line.dropFirst(6).trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if value.isEmpty { return true }
            title = value
            return false
        }
        let kept = rest.joined(separator: "\n")
        return (title, kept.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : kept, lines[(end + 1)...].joined(separator: "\n"))
    }

    func blocks(from text: String) -> [Block] {
        var result = parse(text.components(separatedBy: "\n"), depth: 0)
        var limit = 0
        for index in result.indices {
            result[index].indent = min(result[index].indent, limit)
            limit = result[index].indent + 1
        }
        return result
    }

    private struct Pending {
        var kind: BlockKind
        var lines: [String]
        var indent: Int
        var checked: Bool?
    }

    private func parse(_ lines: [String], depth: Int) -> [Block] {
        var result: [Block] = []
        var pending: Pending?
        /// Einrückung der offenen Listenpunkte in Leerzeichen.
        var open: [Int] = []
        var wasBlank = true

        func flush() {
            guard let current = pending else { return }
            pending = nil
            append(current, to: &result)
        }
        func level(_ leading: Int) -> Int { open.prefix { $0 < leading }.count }

        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let leading = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            index += 1

            if trimmed.isEmpty {
                flush()
                wasBlank = true
                continue
            }
            defer { wasBlank = false }

            // Codeblock
            if let fence = trimmed.first, fence == "`" || fence == "~", trimmed.prefix(while: { $0 == fence }).count >= 3 {
                let count = trimmed.prefix { $0 == fence }.count
                let info = trimmed.dropFirst(count)
                if !info.contains("`") {
                    flush()
                    var code: [String] = []
                    while index < lines.count {
                        let next = lines[index]
                        index += 1
                        let mark = next.trimmingCharacters(in: .whitespaces)
                        if mark.count >= count, mark.allSatisfy({ $0 == fence }) { break }
                        // Einrückung des Zauns gehört nicht zum Code.
                        var rest = Substring(next)
                        for _ in 0..<leading where rest.first == " " { rest = rest.dropFirst() }
                        code.append(String(rest))
                    }
                    var block = Block(kind: .code, text: code.joined(separator: "\n"), indent: level(leading))
                    block.language = info.split(separator: " ").first.map { CodeLanguage(tag: String($0))?.rawValue ?? String($0) }
                    result.append(block)
                    continue
                }
            }

            // Hinweisbox und Aufklapper aus HTML
            if depth < 8, let tag = ["aside", "details"].first(where: { trimmed.lowercased().hasPrefix("<\($0)>") || trimmed.lowercased().hasPrefix("<\($0) ") }) {
                flush()
                var inner = [String(trimmed[(trimmed.firstIndex(of: ">").map(trimmed.index(after:)) ?? trimmed.endIndex)...])]
                var nesting = 1
                while true {
                    let last = inner[inner.count - 1].lowercased()
                    nesting -= last.components(separatedBy: "</\(tag)>").count - 1
                    if nesting <= 0 || index >= lines.count { break }
                    inner.append(lines[index])
                    if lines[index].lowercased().contains("<\(tag)>") { nesting += 1 }
                    index += 1
                }
                if let close = inner[inner.count - 1].range(of: "</\(tag)>", options: [.caseInsensitive, .backwards]) {
                    let after = String(inner[inner.count - 1][close.upperBound...])
                    inner[inner.count - 1] = String(inner[inner.count - 1][..<close.lowerBound])
                    if !after.trimmingCharacters(in: .whitespaces).isEmpty { inner.append(after) }
                }
                result += container(tag, inner, indent: level(leading), depth: depth)
                continue
            }

            // Tabelle: Originaltext, denn Folio hat keinen Tabellenblock.
            if trimmed.hasPrefix("|"), index < lines.count,
               lines[index].trimmingCharacters(in: .whitespaces).wholeMatch(of: /\|?[ :|-]*-[ :|-]*/) != nil, lines[index].contains("|") {
                flush()
                var table = [trimmed]
                while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    table.append(lines[index].trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                result.append(Block(kind: .code, text: table.joined(separator: "\n"), indent: level(leading)))
                continue
            }

            // Unterstrichene Überschrift
            if let current = pending, current.kind == .paragraph, current.lines.count == 1, !wasBlank, trimmed.count >= 2,
               trimmed.allSatisfy({ $0 == "=" }) || trimmed.count >= 3 && trimmed.allSatisfy({ $0 == "-" }) {
                pending?.kind = trimmed.first == "=" ? .heading1 : .heading2
                flush()
                continue
            }
            if trimmed.count >= 3, ["-", "*", "_"].contains(where: { mark in trimmed.filter { $0 != " " }.allSatisfy { String($0) == mark } }),
               trimmed.filter({ $0 != " " }).count >= 3 {
                flush()
                result.append(Block(kind: .divider, indent: level(leading)))
                continue
            }

            if trimmed.hasPrefix(">") {
                let content = String(trimmed.dropFirst().drop { $0 == " " })
                if pending?.kind == .quote, !wasBlank { pending?.lines.append(content) } else {
                    flush()
                    pending = Pending(kind: .quote, lines: [content], indent: level(leading))
                }
                continue
            }

            let hashes = trimmed.prefix { $0 == "#" }.count
            if (1...6).contains(hashes), trimmed.dropFirst(hashes).first == " " {
                flush()
                let kind: BlockKind = hashes == 1 ? .heading1 : (hashes == 2 ? .heading2 : .heading3)
                pending = Pending(kind: kind, lines: [trimmed.dropFirst(hashes).trimmingCharacters(in: .whitespaces)], indent: level(leading))
                flush()
                continue
            }

            // "[ ] " ohne Listenzeichen ist nur beim Tippen ein Kürzel.
            let isBare = trimmed.hasPrefix("[")
            if !isBare, let match = MarkdownParser.shortcut(in: trimmed + (trimmed.hasSuffix("]") || trimmed.count == 1 ? " " : "")), match.kind.isList {
                flush()
                open.removeAll { $0 >= leading }
                pending = Pending(
                    kind: match.kind, lines: [String(trimmed.dropFirst(match.length))], indent: open.count,
                    checked: match.kind == .task ? match.checked : nil
                )
                open.append(leading)
                continue
            }

            if let current = pending, !wasBlank, current.kind != .quote {
                pending?.lines.append(trimmed)
            } else {
                flush()
                let depth = level(leading)
                open = Array(open.prefix(depth))
                pending = Pending(kind: .paragraph, lines: [trimmed], indent: depth)
            }
        }
        flush()
        return result
    }

    private func append(_ pending: Pending, to result: inout [Block]) {
        var kind = pending.kind, lines = pending.lines, icon: String?
        if kind == .quote, let match = lines[0].firstMatch(of: /^\[!([A-Za-z-]+)\][+-]? ?/) {
            // Hinweis im Stil von Obsidian
            lines[0] = String(lines[0][match.range.upperBound...])
            if lines[0].isEmpty { lines[0] = match.1.capitalized }
            kind = .callout
            icon = "💡"
        }
        let content = inline.parse(lines.joined(separator: "\n"))
        let images = takeImages().map { image in
            var image = image
            image.indent = pending.indent
            return image
        }
        if content.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !images.isEmpty, kind == .paragraph {
            result += images
            return
        }
        var block = Block(kind: kind, indent: pending.indent, checked: pending.checked)
        block.content = content
        block.icon = icon
        result.append(block)
        result += images
    }

    private func container(_ tag: String, _ lines: [String], indent: Int, depth: Int) -> [Block] {
        var lines = lines
        var head = Block(kind: tag == "aside" ? .callout : .toggle, indent: indent)
        if tag == "details" {
            let text = lines.joined(separator: "\n")
            if let start = text.range(of: "<summary>", options: .caseInsensitive), let end = text.range(of: "</summary>", options: .caseInsensitive),
               start.upperBound <= end.lowerBound {
                head.content = inline.parse(text[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines))
                lines = (text[..<start.lowerBound] + text[end.upperBound...]).components(separatedBy: "\n")
            }
        } else {
            // Symbolbilder von Notion liegen im Netz und haben keinen Inhalt.
            lines = lines.map { $0.replacing(/<img [^>]*>/, with: "") }
        }
        var children = parse(lines, depth: depth + 1)
        if tag == "aside" {
            head.icon = "💡"
            if let first = children.first, first.kind == .paragraph {
                head.content = first.content
                children.removeFirst()
                if let emoji = head.text.first, emoji.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }) {
                    head.icon = String(emoji)
                    let rest = head.text.dropFirst()
                    let skipped = String(emoji).utf16.count + rest.prefix { $0.isWhitespace }.utf16.count
                    head.content = head.content.slice(skipped..<head.content.length)
                    // Neuere Exporte setzen das Symbol in eine eigene Zeile.
                    if head.content.length == 0, let next = children.first, next.kind == .paragraph {
                        head.content = next.content
                        children.removeFirst()
                    }
                }
            }
        }
        for position in children.indices { children[position].indent += indent + 1 }
        return [head] + children
    }
}
