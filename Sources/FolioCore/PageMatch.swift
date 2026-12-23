import Foundation

/// Occurrence of a search text in a block or table cell.
public struct TextMatch: Hashable, Sendable {
    /// Block, or cell of a table.
    public let fieldID: UUID
    /// UTF-16 positions in the text of the field.
    public let range: Range<Int>

    public init(fieldID: UUID, range: Range<Int>) {
        self.fieldID = fieldID
        self.range = range
    }
}

extension Page {
    /// All occurrences in reading order, including collapsed blocks. Ignores case and accents.
    /// File names and titles of linked pages are not text of this page.
    public func matches(for query: String) -> [TextMatch] {
        guard !query.isEmpty else { return [] }
        return blocks.flatMap { block -> [TextMatch] in
            switch block.kind {
            case .divider, .page, .file: return []
            default: break
            }
            let fields = block.table.map { $0.cells.map { ($0.id, $0.content.text) } } ?? [(block.id, block.text)]
            return fields.flatMap { id, text in Self.ranges(of: query, in: text as NSString).map { TextMatch(fieldID: id, range: $0) } }
        }
    }

    private static func ranges(of query: String, in text: NSString) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start = 0
        while start < text.length {
            let found = text.range(
                of: query, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: start, length: text.length - start)
            )
            guard found.location != NSNotFound, found.length > 0 else { break }
            result.append(found.location..<found.upperBound)
            start = found.upperBound
        }
        return result
    }

    /// Collapsed toggles that hide the block.
    public func collapsedToggles(hiding blockID: UUID) -> [UUID] {
        guard let index = index(of: blockID) else { return [] }
        var limit = blocks[index].indent
        var result: [UUID] = []
        for block in blocks[..<index].reversed() where block.indent < limit {
            limit = block.indent
            if block.kind == .toggle, block.isCollapsed { result.append(block.id) }
        }
        return result
    }
}
