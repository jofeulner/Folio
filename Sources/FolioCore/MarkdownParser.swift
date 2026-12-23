import Foundation

/// Block level of Markdown, for shortcuts and multi-line pasting.
public enum MarkdownParser {
    /// Shortcut at the start of a line such as "- " or "# ". Returns the block type and the length of the shortcut.
    public static func shortcut(in line: String) -> (kind: BlockKind, length: Int, checked: Bool)? {
        let fixed: [(String, BlockKind, Bool)] = [
            ("- [ ] ", .task, false), ("- [x] ", .task, true), ("- [X] ", .task, true),
            ("[] ", .task, false), ("[ ] ", .task, false), ("[x] ", .task, true),
            ("### ", .heading3, false), ("## ", .heading2, false), ("# ", .heading1, false),
            ("- ", .bulleted, false), ("* ", .bulleted, false), ("+ ", .bulleted, false),
        ]
        for (prefix, kind, checked) in fixed where line.hasPrefix(prefix) { return (kind, prefix.count, checked) }
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        if !digits.isEmpty, digits.count <= 9, line.dropFirst(digits.count).hasPrefix(". ") {
            return (.numbered, digits.count + 2, false)
        }
        return nil
    }

    public static func blocks(from text: String) -> [Block] {
        var result: [Block] = []
        var code: [String]?
        var language: String?
        func codeBlock(_ lines: [String]) -> Block {
            var block = Block(kind: .code, text: lines.joined(separator: "\n"))
            block.language = language
            return block
        }
        let lines = text.components(separatedBy: "\n")
        var tableEnd = 0
        for (index, line) in lines.enumerated() where index >= tableEnd {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if code != nil {
                if trimmed == "```" {
                    result.append(codeBlock(code ?? []))
                    code = nil
                } else {
                    // In place, because copying the array for every line is slow.
                    code?.append(line)
                }
                continue
            }
            if trimmed.hasPrefix("```"), !trimmed.dropFirst(3).contains("`") {
                let tag = trimmed.dropFirst(3).split(separator: " ").first.map(String.init)
                language = tag.map { CodeLanguage(tag: $0)?.rawValue ?? $0 }
                code = []
                continue
            }
            if trimmed.isEmpty { continue }
            if let length = MarkdownTable.length(in: lines[index...]) {
                tableEnd = index + length
                result.append(MarkdownTable.block(from: Array(lines[index..<tableEnd])) {
                    RichText($0.replacing(/<br ?\/?>/, with: "\n"))
                })
                continue
            }
            if trimmed == "---" || trimmed == "***" { result.append(Block(kind: .divider)); continue }

            let leading = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            if let match = shortcut(in: trimmed + (trimmed.hasSuffix("]") || trimmed == "-" ? " " : "")) {
                let text = String(trimmed.dropFirst(match.length))
                let level = match.kind.isList ? leading / 2 : 0
                // Nothing can be more than one level deeper than its predecessor.
                let limit = result.last.map { $0.kind.isList ? $0.indent + 1 : $0.indent } ?? 0
                result.append(Block(
                    kind: match.kind, text: text, indent: min(level, limit),
                    checked: match.kind == .task ? match.checked : nil
                ))
            } else if trimmed.hasPrefix("> ") {
                result.append(Block(kind: .quote, text: String(trimmed.dropFirst(2))))
            } else {
                result.append(Block(text: line))
            }
        }
        // An unclosed code block keeps its text.
        if let code { result.append(codeBlock(code)) }
        return result
    }
}
