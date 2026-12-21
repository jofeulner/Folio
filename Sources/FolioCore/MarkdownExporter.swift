import Foundation

public enum MarkdownExporter {
    /// assetFolder ist der Ordner der Bilder und Dateien neben der Markdown-Datei.
    public static func markdown(
        for page: Page, untitled: String = "Ohne Titel", assetFolder: String = "Assets",
        properties: [(name: String, text: String)] = [],
        pageTitle: (UUID) -> String? = { _ in nil }
    ) -> String {
        var output = "# " + singleLine((page.icon.map { $0 + " " } ?? "") + (page.title.isEmpty ? untitled : page.title))
        for (index, property) in properties.enumerated() {
            output += (index == 0 ? "\n\n" : "\n") + "- **\(singleLine(property.name)):** \(singleLine(property.text))"
        }
        return output + body(page, untitled: untitled, assetFolder: assetFolder, pageTitle: pageTitle) + "\n"
    }

    /// Nur Blöcke, etwa für die Zwischenablage.
    public static func markdown(
        for blocks: [Block], untitled: String = "Ohne Titel", pageTitle: (UUID) -> String? = { _ in nil }
    ) -> String {
        String(body(Page(blocks: blocks), untitled: untitled, assetFolder: "Assets", pageTitle: pageTitle).drop { $0 == "\n" })
    }

    private static func body(_ page: Page, untitled: String, assetFolder: String, pageTitle: (UUID) -> String?) -> String {
        var output = ""
        let numbers = page.listNumbers
        var previousWasList = false
        var ancestors: [Block] = []
        for block in page.blocks {
            while let last = ancestors.last, last.indent >= block.indent { ancestors.removeLast() }
            let padding = String(repeating: "    ", count: ancestors.filter(\.kind.isList).count)
            ancestors.append(block)
            if block.text.isEmpty, block.kind == .paragraph || ((block.kind == .image || block.kind == .file) && block.asset == nil) { continue }

            let text = inline(block.content.refreshingPageLinks(pageTitle))
            let continued = text.replacingOccurrences(of: "\n", with: "\n" + padding + "  ")
            let line = switch block.kind {
            case .paragraph: text.replacingOccurrences(of: "\n", with: "\n" + padding)
            case .heading1: "# " + singleLine(text)
            case .heading2: "## " + singleLine(text)
            case .heading3: "### " + singleLine(text)
            case .task: (block.checked == true ? "- [x] " : "- [ ] ") + continued
            case .bulleted, .toggle: "- " + continued
            case .numbered: "\(numbers[block.id] ?? 1). " + continued
            case .quote: "> " + text.replacingOccurrences(of: "\n", with: "\n" + padding + "> ")
            case .callout:
                "> " + (block.icon.map { $0 + " " } ?? "") + text.replacingOccurrences(of: "\n", with: "\n" + padding + "> ")
            case .code: fenced(block.text, language: block.language).replacingOccurrences(of: "\n", with: "\n" + padding)
            case .table:
                block.table.map { MarkdownTable.lines($0) { inline($0.refreshingPageLinks(pageTitle)) } }?.joined(separator: "\n" + padding) ?? ""
            case .divider: "---"
            case .image: "![\(singleLine(block.text))](<\(assetFolder)/\(block.asset ?? "")>)"
            case .file: "[\(label(block.text))](<\(assetFolder)/\(block.asset ?? "")>)"
            case .page: "📄 " + singleLine(block.pageID.flatMap(pageTitle) ?? untitled)
            }
            output += (previousWasList && block.kind.isList ? "\n" : "\n\n") + padding + line
            previousWasList = block.kind.isList
        }
        return output
    }

    /// Eine Ansicht als Tabelle, mit ihren Filtern, ihrer Sortierung und ihren sichtbaren Spalten.
    public static func table(
        for page: Page, database: Database, view: SavedView, entries: [Page],
        index: PageIndex = .empty, titleColumn: String = "Name", untitled: String = "Ohne Titel"
    ) -> String {
        func cell(_ text: String) -> String {
            singleLine(text).replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "|", with: "\\|")
        }
        func line(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
        let columns = database.properties.filter { !(view.hidden ?? []).contains($0.id) }
        let heading = "# " + singleLine((page.icon.map { $0 + " " } ?? "") + (page.title.isEmpty ? untitled : page.title))
        let rows = database.rows(entries, in: view, index: index).map { entry in
            line([cell(entry.title.isEmpty ? untitled : entry.title)] + columns.map { cell(database.text(of: $0, in: entry, index: index)) })
        }
        return ([heading, "", line([titleColumn] + columns.map { cell($0.name) }), line(Array(repeating: "---", count: columns.count + 1))]
            + rows).joined(separator: "\n") + "\n"
    }

    private static func fenced(_ code: String, language: String?) -> String {
        var fence = "```"
        while code.contains(fence) { fence += "`" }
        // Der Name steht in der Zaunzeile und darf sie nicht verlassen.
        let tag = language.map { $0.filter { !$0.isWhitespace && $0 != "`" } } ?? ""
        return fence + tag + "\n" + code + "\n" + fence
    }

    /// Setzt Bereiche in verschachtelte Markdown-Zeichen um. Farben haben keine Entsprechung.
    private static func inline(_ content: RichText) -> String {
        // Seitenverweise führen nur innerhalb von Folio irgendwohin.
        let marks = content.marks.filter { $0.style != .color && $0.style != .background && $0.linkedPageID == nil }
        guard !marks.isEmpty else { return content.text }
        func delimiters(_ mark: TextMark) -> (String, String) {
            switch mark.style {
            case .bold: ("**", "**")
            case .italic: ("*", "*")
            case .strikethrough: ("~~", "~~")
            case .code: ("`", "`")
            case .underline: ("<u>", "</u>")
            case .link: ("[", "](<\(mark.value ?? "")>)")
            case .color, .background: ("", "")
            }
        }
        let source = content.text as NSString
        let bounds = Set([0, source.length] + marks.flatMap { [$0.start, $0.end] }).sorted()
        var output = ""
        var open: [TextMark] = []
        for (position, next) in zip(bounds, bounds.dropFirst() + [source.length]) {
            while open.contains(where: { $0.end <= position }) { output += delimiters(open.removeLast()).1 }
            let starting = marks.filter { $0.start <= position && $0.end > position && !open.contains($0) }
            // Code zuletzt öffnen, darin gelten keine anderen Zeichen.
            for mark in starting.sorted(by: { ($0.style == .code ? 1 : 0, -$0.end) < ($1.style == .code ? 1 : 0, -$1.end) }) {
                output += delimiters(mark).0
                open.append(mark)
            }
            output += source.substring(with: NSRange(location: position, length: next - position))
        }
        return output
    }

    private static func label(_ text: String) -> String {
        ["\\", "[", "]"].reduce(singleLine(text)) { $0.replacingOccurrences(of: $1, with: "\\" + $1) }
    }

    private static func singleLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: " ")
    }
}
