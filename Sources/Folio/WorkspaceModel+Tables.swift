import FolioCore
import Foundation

extension WorkspaceModel {
    /// Ändert eine Tabelle in einem Schritt. Liefert die Änderung eine Zelle, bekommt sie den Cursor.
    func editTable(_ blockID: UUID, of id: UUID, _ change: (inout TextTable) -> UUID?) {
        var target: UUID?
        mutate(id) { page in
            guard let index = page.index(of: blockID), var table = page.blocks[index].table else { return }
            target = change(&table)
            page.blocks[index].table = table
        }
        if let target { focus(.block(target), of: id) }
    }

    /// Verteilt kopierte Tabellenzellen. Liefert false, wenn der Text keine enthält.
    func pasteCells(_ text: String, into cellID: UUID, of id: UUID) -> Bool {
        guard text.contains("\t"), let block = page(id)?.tableBlock(containing: cellID) else { return false }
        let lines = (text.hasSuffix("\n") ? String(text.dropLast()) : text).components(separatedBy: "\n")
        editTable(block.id, of: id) {
            $0.fill(lines.map { $0.components(separatedBy: "\t") }, from: cellID)
            return cellID
        }
        return true
    }

    func handle(_ command: EditorCommand, cell cellID: UUID, in block: Block, page: Page) -> Bool {
        guard let table = block.table, let (row, column) = table.position(of: cellID) else { return false }
        let id = page.id
        let visible = page.visibleBlocks
        let index = visible.firstIndex { $0.id == block.id } ?? 0
        switch command {
        case .insertNewline:
            if row + 1 < table.rows.count {
                focus(.block(table.rows[row + 1][column].id), of: id)
            } else if index + 1 < visible.count, visible[index + 1].kind == .paragraph, visible[index + 1].text.isEmpty {
                focus(.block(visible[index + 1].id), of: id, at: 0)
            } else {
                let new = Block()
                mutate(id) { $0.insert(new, after: block.id) }
                focus(.block(new.id), of: id, at: 0)
            }
        case .moveDown(atEdge: true):
            if row + 1 < table.rows.count {
                focus(.block(table.rows[row + 1][column].id), of: id, at: 0)
            } else {
                guard let next = Self.firstField(in: visible[(index + 1)...]) else { return false }
                focus(next, of: id, at: 0)
            }
        case .moveUp(atEdge: true):
            focus(row > 0 ? .block(table.rows[row - 1][column].id) : Self.lastField(in: visible[..<index]) ?? .title, of: id)
        case .indent:
            let position = row * table.columnCount + column + 1
            if position < table.cells.count {
                focus(.block(table.cells[position].id), of: id)
            } else {
                editTable(block.id, of: id) {
                    $0.insertRow(at: $0.rows.count)
                    return $0.rows[$0.rows.count - 1][0].id
                }
            }
        case .outdent:
            let position = row * table.columnCount + column - 1
            if position >= 0 { focus(.block(table.cells[position].id), of: id) }
        case .moveBlock(let step):
            moveBlock(block.id, by: step, of: id)
            focus(.block(cellID), of: id)
        case .duplicate: duplicateBlock(block.id, of: id)
        case .toggleStyle(let style, let range): toggleStyle(style, in: range, block: cellID, of: id)
        case .setLink(let address, let range): setStyle(.link, value: address, in: range, block: cellID, of: id)
        case .deleteBackwardAtStart, .toggleChecked, .moveUp, .moveDown, .cancel, .extendSelection, .selectAllBlocks: return false
        }
        return true
    }
}
