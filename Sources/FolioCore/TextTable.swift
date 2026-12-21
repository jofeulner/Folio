import Foundation

/// Zelle einer Tabelle im Text. Ihre ID wirkt im Editor wie die eines Textblocks.
public struct TableCell: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var content: RichText

    public init(id: UUID = UUID(), content: RichText = RichText()) {
        self.id = id
        self.content = content
    }

    private enum CodingKeys: String, CodingKey, CaseIterable { case id, text, marks }
    static let fieldNames = Set(CodingKeys.allCases.map(\.rawValue))

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        content = try RichText.validated(
            container.decode(String.self, forKey: .text), marks: container.decodeIfPresent([TextMark].self, forKey: .marks) ?? []
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(content.text, forKey: .text)
        if !content.marks.isEmpty { try container.encode(content.marks, forKey: .marks) }
    }
}

/// Einfache Tabelle im Text. Immer rechteckig, mit mindestens einer Zelle.
public struct TextTable: Hashable, Codable, Sendable {
    public private(set) var rows: [[TableCell]]
    public var hasHeaderRow: Bool
    public var hasHeaderColumn: Bool

    public var columnCount: Int { rows[0].count }
    public var cells: [TableCell] { rows.flatMap { $0 } }

    public init(_ contents: [[RichText]] = Array(repeating: [RichText(), RichText()], count: 3), hasHeaderRow: Bool = true) {
        let width = max(contents.map(\.count).max() ?? 0, 1)
        rows = (contents.isEmpty ? [[]] : contents).map { row in
            (0..<width).map { TableCell(content: $0 < row.count ? row[$0] : RichText()) }
        }
        self.hasHeaderRow = hasHeaderRow
        hasHeaderColumn = false
    }

    private enum CodingKeys: String, CodingKey, CaseIterable { case rows, headerRow, headerColumn }
    static let fieldNames = Set(CodingKeys.allCases.map(\.rawValue))

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rows = try container.decode([[TableCell]].self, forKey: .rows)
        hasHeaderRow = try container.decodeIfPresent(Bool.self, forKey: .headerRow) ?? false
        hasHeaderColumn = try container.decodeIfPresent(Bool.self, forKey: .headerColumn) ?? false
        guard let width = rows.first?.count, width > 0, rows.allSatisfy({ $0.count == width }) else { throw PageFormatError.invalidValue("table") }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rows, forKey: .rows)
        if hasHeaderRow { try container.encode(true, forKey: .headerRow) }
        if hasHeaderColumn { try container.encode(true, forKey: .headerColumn) }
    }

    public func position(of id: UUID) -> (row: Int, column: Int)? {
        for (row, cells) in rows.enumerated() {
            if let column = cells.firstIndex(where: { $0.id == id }) { return (row, column) }
        }
        return nil
    }

    public subscript(id: UUID) -> RichText? {
        get { position(of: id).map { rows[$0.row][$0.column].content } }
        set {
            guard let newValue, let (row, column) = position(of: id) else { return }
            rows[row][column].content = newValue
        }
    }

    // MARK: Aufbau

    public mutating func insertRow(at index: Int) {
        rows.insert((0..<columnCount).map { _ in TableCell() }, at: min(max(index, 0), rows.count))
    }

    public mutating func insertColumn(at index: Int) {
        let index = min(max(index, 0), columnCount)
        for row in rows.indices { rows[row].insert(TableCell(), at: index) }
    }

    /// Die letzte Zeile und die letzte Spalte bleiben, dafür gibt es das Löschen des Blocks.
    public mutating func removeRow(at index: Int) {
        if rows.count > 1, rows.indices.contains(index) { rows.remove(at: index) }
    }

    public mutating func removeColumn(at index: Int) {
        guard columnCount > 1, rows[0].indices.contains(index) else { return }
        for row in rows.indices { rows[row].remove(at: index) }
    }

    public mutating func moveRow(at index: Int, by step: Int) {
        if rows.indices.contains(index), rows.indices.contains(index + step) { rows.swapAt(index, index + step) }
    }

    public mutating func moveColumn(at index: Int, by step: Int) {
        guard rows[0].indices.contains(index), rows[0].indices.contains(index + step) else { return }
        for row in rows.indices { rows[row].swapAt(index, index + step) }
    }

    /// Schreibt Texte ab einer Zelle und vergrößert die Tabelle, wenn sie nicht reicht.
    public mutating func fill(_ texts: [[String]], from id: UUID) {
        guard let start = position(of: id), let width = texts.map(\.count).max() else { return }
        while rows.count < start.row + texts.count { insertRow(at: rows.count) }
        while columnCount < start.column + width { insertColumn(at: columnCount) }
        for (row, line) in texts.enumerated() {
            for (column, text) in line.enumerated() { rows[start.row + row][start.column + column].content = RichText(text) }
        }
    }

    func withNewIDs() -> TextTable {
        var copy = self
        copy.rows = rows.map { $0.map { TableCell(content: $0.content) } }
        return copy
    }
}

/// Tabellen in Markdown, für Import, Einfügen und Export.
enum MarkdownTable {
    /// Mehr Zellen machen den Editor zäh. Größere Tabellen bleiben als Text erhalten.
    static let cellLimit = 1000

    /// Zahl der Zeilen, die ab hier zu einer Tabelle gehören.
    static func length(in lines: ArraySlice<String>) -> Int? {
        guard lines.count >= 2, let head = lines.first, head.contains("|") else { return nil }
        let rule = lines[lines.startIndex + 1].trimmingCharacters(in: .whitespaces)
        guard rule.contains("|"), cells(rule).allSatisfy({ $0.wholeMatch(of: /:?-+:?/) != nil }), cells(rule).count == cells(head).count else { return nil }
        return 2 + lines.dropFirst(2).prefix { $0.contains("|") }.count
    }

    static func cells(_ line: String) -> [String] {
        var result: [String] = [], current = "", isEscaped = false, endsOpen = true
        for character in line.trimmingCharacters(in: .whitespaces) {
            endsOpen = true
            if isEscaped {
                current += character == "|" ? "|" : "\\" + String(character)
                isEscaped = false
            } else if character == "\\" {
                isEscaped = true
            } else if character == "|" {
                result.append(current)
                current = ""
                endsOpen = false
            } else {
                current.append(character)
            }
        }
        if isEscaped { current += "\\" }
        if endsOpen { result.append(current) }
        if line.trimmingCharacters(in: .whitespaces).hasPrefix("|"), !result.isEmpty { result.removeFirst() }
        return result.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func block(from lines: [String], parse: (String) -> RichText) -> Block {
        var rows = lines.enumerated().filter { $0.offset != 1 }.map { cells($0.element) }
        guard rows.count * (rows.map(\.count).max() ?? 0) <= cellLimit else {
            return Block(kind: .code, text: lines.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n"))
        }
        // Markdown verlangt eine Kopfzeile. Eine leere steht für eine Tabelle ohne Kopf.
        let hasHeader = rows.count == 1 || rows[0].contains { !$0.isEmpty }
        if !hasHeader { rows.removeFirst() }
        var block = Block(kind: .table)
        block.table = TextTable(rows.map { $0.map(parse) }, hasHeaderRow: hasHeader)
        return block
    }

    static func lines(_ table: TextTable, inline: (RichText) -> String) -> [String] {
        func line(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
        var rows = table.rows.map { row in
            line(row.map { inline($0.content).replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: "<br>") })
        }
        if !table.hasHeaderRow { rows.insert(line(Array(repeating: "", count: table.columnCount)), at: 0) }
        rows.insert(line(Array(repeating: "---", count: table.columnCount)), at: 1)
        return rows
    }
}

extension RichText {
    /// Prüft Bereiche aus einer Datei, statt sie still zu kürzen.
    static func validated(_ text: String, marks: [TextMark]) throws -> RichText {
        let length = (text as NSString).length
        for mark in marks {
            let isColor = mark.style == .color || mark.style == .background
            guard mark.start >= 0, mark.length > 0, mark.start <= length, mark.length <= length - mark.start,
                  !isColor || mark.value.flatMap(BlockColor.init) != nil, mark.style != .link || mark.value != nil
            else { throw PageFormatError.invalidValue("marks") }
        }
        return RichText(text, marks: marks)
    }
}

extension Block {
    /// Eigener Text und der aller Zellen.
    public var contents: [RichText] { table.map { $0.cells.map(\.content) } ?? [content] }

    public mutating func refreshPageLinks(_ title: (UUID) -> String?) {
        guard contents.contains(where: { !$0.marks.isEmpty }) else { return }
        content = content.refreshingPageLinks(title)
        for cell in table?.cells ?? [] where !cell.content.marks.isEmpty { table?[cell.id] = cell.content.refreshingPageLinks(title) }
    }
}

extension Page {
    /// Tabellenblock, zu dem die Zelle gehört.
    public func tableBlock(containing cellID: UUID) -> Block? { blocks.first { $0.table?.position(of: cellID) != nil } }

    /// Block mit dieser ID. Eine Zelle erscheint als Absatz.
    public func textBlock(_ id: UUID) -> Block? {
        if let index = index(of: id) { return blocks[index] }
        guard let content = tableBlock(containing: id)?.table?[id] else { return nil }
        var block = Block(id: id)
        block.content = content
        return block
    }

    /// Ändert einen Block. Bei einer Zelle zählt nur der Text.
    public mutating func changeTextBlock(_ id: UUID, _ change: (inout Block) -> Void) {
        if let index = index(of: id) { return change(&blocks[index]) }
        guard var block = textBlock(id), let table = tableBlock(containing: id), let index = index(of: table.id) else { return }
        change(&block)
        blocks[index].table?[id] = block.content
    }
}
