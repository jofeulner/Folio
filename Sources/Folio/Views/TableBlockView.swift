import FolioCore
import SwiftUI

/// Simple table in the text. Every cell is a text view like a block.
struct TableBlockView: View {
    private static let minimumColumnWidth: CGFloat = 120

    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let blockID: UUID
    let table: TextTable
    @State private var hovered: UUID?
    @State private var isHovering = false
    @State private var width = Theme.columnWidth

    var body: some View {
        let columnWidth = max(Self.minimumColumnWidth, (width / CGFloat(table.columnCount)).rounded(.down))
        let position = hovered.flatMap(table.position)
        VStack(alignment: .leading, spacing: 2) {
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(table.rows.enumerated()), id: \.element.first?.id) { row, cells in
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(Array(cells.enumerated()), id: \.element.id) { column, cell in
                                TableCellView(pageID: pageID, cell: cell, row: row, column: column, isHeader: isHeader(row, column))
                                    .frame(width: columnWidth, alignment: .topLeading)
                                    .frame(maxHeight: .infinity, alignment: .top)
                                    .background { cellBackground(cell, row: row, column: column) }
                                    .overlay(alignment: .trailing) { if column + 1 < cells.count { line.frame(width: 1) } }
                                    .overlay(alignment: .bottom) { if row + 1 < table.rows.count { line.frame(height: 1) } }
                                    .overlay(alignment: .top) { if row == 0 { columnMenu(column, isVisible: position?.column == column) } }
                                    .overlay(alignment: .leading) { if column == 0 { rowMenu(row, isVisible: position?.row == row) } }
                                    .onHover { inside in
                                        if inside { hovered = cell.id } else if hovered == cell.id { hovered = nil }
                                    }
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .overlay { Rectangle().strokeBorder(.theme(Theme.line), lineWidth: 1).allowsHitTesting(false) }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
            .overlay(alignment: .trailing) {
                addButton(L("Spalte anfügen")) {
                    $0.insertColumn(at: $0.columnCount)
                    return $0.rows[0][$0.columnCount - 1].id
                }
                .frame(width: 14)
                .offset(x: 17)
            }
            addButton(L("Zeile anfügen")) {
                $0.insertRow(at: $0.rows.count)
                return $0.rows[$0.rows.count - 1][0].id
            }
            .frame(height: 14)
        }
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Tabelle"))
    }

    private var line: some View { Rectangle().fill(.theme(Theme.line)).allowsHitTesting(false) }

    private func isHeader(_ row: Int, _ column: Int) -> Bool { table.hasHeaderRow && row == 0 || table.hasHeaderColumn && column == 0 }

    /// A click next to a short text also puts the caret into the cell.
    private func cellBackground(_ cell: TableCell, row: Int, column: Int) -> some View {
        Button { model.focus(.block(cell.id), of: pageID) } label: {
            Rectangle().fill(.theme(isHeader(row, column) ? Theme.sidebar : Theme.page)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityHidden(true)
    }

    // MARK: Rows and columns

    private func rowMenu(_ row: Int, isVisible: Bool) -> some View {
        menu(L("Aktionen für Zeile \(String(row + 1))"), isVisible: isVisible, size: CGSize(width: 7, height: 20)) {
            button(L("Zeile darüber einfügen"), "arrow.up.to.line") { $0.insertRow(at: row); return $0.rows[row][0].id }
            button(L("Zeile darunter einfügen"), "arrow.down.to.line") { $0.insertRow(at: row + 1); return $0.rows[row + 1][0].id }
            Divider()
            button(L("Nach oben"), "arrow.up") { $0.moveRow(at: row, by: -1); return nil }.disabled(row == 0)
            button(L("Nach unten"), "arrow.down") { $0.moveRow(at: row, by: 1); return nil }.disabled(row + 1 == table.rows.count)
            Divider()
            button(L("Zeile löschen"), "trash") { $0.removeRow(at: row); return nil }.disabled(table.rows.count == 1)
        }
    }

    private func columnMenu(_ column: Int, isVisible: Bool) -> some View {
        menu(L("Aktionen für Spalte \(String(column + 1))"), isVisible: isVisible, size: CGSize(width: 20, height: 7)) {
            button(L("Spalte links einfügen"), "arrow.left.to.line") { $0.insertColumn(at: column); return $0.rows[0][column].id }
            button(L("Spalte rechts einfügen"), "arrow.right.to.line") { $0.insertColumn(at: column + 1); return $0.rows[0][column + 1].id }
            Divider()
            button(L("Nach links"), "arrow.left") { $0.moveColumn(at: column, by: -1); return nil }.disabled(column == 0)
            button(L("Nach rechts"), "arrow.right") { $0.moveColumn(at: column, by: 1); return nil }.disabled(column + 1 == table.columnCount)
            Divider()
            button(L("Spalte löschen"), "trash") { $0.removeColumn(at: column); return nil }.disabled(table.columnCount == 1)
        }
    }

    private func button(_ title: String, _ symbol: String, _ change: @escaping (inout TextTable) -> UUID?) -> some View {
        Button(title, systemImage: symbol) { model.editTable(blockID, of: pageID, change) }
    }

    private func menu(_ label: String, isVisible: Bool, size: CGSize, @ViewBuilder items: () -> some View) -> some View {
        Menu(content: items) {
            Capsule().fill(.theme(Theme.placeholder)).frame(width: size.width, height: size.height).contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .focusable(false)
        .opacity(isVisible ? 1 : 0.01)
        .help(label)
        .accessibilityLabel(label)
    }

    private func addButton(_ label: String, _ change: @escaping (inout TextTable) -> UUID?) -> some View {
        Button { model.editTable(blockID, of: pageID, change) } label: {
            Image(systemName: "plus").font(.system(size: 10))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.theme(Theme.hover), in: .rect(cornerRadius: 3))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .foregroundStyle(.theme(Theme.secondaryText))
        .opacity(isHovering ? 1 : 0.01)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A view of its own so that only the changed cell is rebuilt while typing.
private struct TableCellView: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let cell: TableCell
    let row: Int
    let column: Int
    let isHeader: Bool

    var body: some View {
        let isAnchor = model.mentionMenu?.blockID == cell.id || model.textSelection?.blockID == cell.id
        return BlockTextView(
            content: cell.content, style: isHeader ? .tableHeader : .tableCell,
            unavailablePages: Set(cell.content.marks.compactMap(\.linkedPageID).filter { model.page($0) == nil || model.isInTrash($0) }),
            label: L("Zeile \(String(row + 1)), Spalte \(String(column + 1))"), placeholder: "", showsPlaceholderAlways: false,
            focus: model.focusRequest.flatMap { $0.pageID == pageID && $0.field == .block(cell.id) ? $0 : nil },
            onContent: { model.updateContent($0, block: cell.id, of: pageID, isComposing: $1, caret: $2) },
            onCommand: { model.handle($0, in: .block(cell.id), of: pageID) },
            onFocusApplied: model.focusApplied,
            onFocusLost: { model.closeMenus(for: cell.id) },
            onSelection: { selected in
                model.selectionChanged(selected.map { TextSelection(pageID: pageID, blockID: cell.id, range: $0.0, rect: $0.1) }, in: cell.id)
            },
            onPasteCells: { model.pasteCells($0, into: cell.id, of: pageID) },
            blockID: cell.id,
            onDragSelect: { model.dragSelection(from: cell.id, to: $0, in: $1, of: pageID) },
            onShiftClick: { model.extendSelection(from: $0, to: cell.id, of: pageID) },
            onCopy: model.addToClipboard,
            onOpenPage: model.openLinkedPage,
            onFocusedRemoval: { model.parkCaret(ParkedCaret(pageID: pageID, blockID: cell.id, utf16Offset: $0)) },
            findHighlight: model.pageFind?.highlight(in: cell.id),
            onRevealed: model.findRevealed
        )
        .anchorPreference(key: EditorAnchorKey.self, value: .bounds) { isAnchor ? $0 : nil }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }
}
