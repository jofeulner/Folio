import AppKit
import FolioCore

extension WorkspaceModel {
    // MARK: Selecting

    /// Position of the selected blocks. nil if nothing is selected or one end no longer exists.
    func selectedRange(in page: Page) -> Range<Int>? {
        guard let selection = blockSelection, selection.pageID == page.id else { return nil }
        return page.blockRange(from: selection.anchor, to: selection.head)
    }

    func selectedBlockIDs(in page: Page) -> Set<UUID> {
        Set(selectedRange(in: page).map { page.blocks[$0].map(\.id) } ?? [])
    }

    func selectBlocks(from anchor: UUID, to head: UUID, of id: UUID) {
        let serial: Int
        if let current = blockSelection, current.pageID == id {
            serial = current.serial
        } else {
            selectionSerial += 1
            serial = selectionSerial
        }
        let new = BlockSelection(pageID: id, anchor: anchor, head: head, serial: serial)
        if new != blockSelection { blockSelection = new }
    }

    /// Without a serial always, otherwise only this selection.
    func clearBlockSelection(serial: Int? = nil) {
        if let current = blockSelection, serial == nil || serial == current.serial { blockSelection = nil }
    }

    /// Block of a table cell, otherwise the block itself.
    func root(of field: UUID, in page: Page) -> UUID? {
        page.index(of: field) != nil ? field : page.tableBlock(containing: field)?.id
    }

    /// Switches from the text to whole blocks.
    func startBlockSelection(_ command: EditorCommand, at field: UUID, of page: Page) -> Bool {
        guard let root = root(of: field, in: page) else { return false }
        switch command {
        case .cancel:
            selectBlocks(from: root, to: root, of: page.id)
        case .extendSelection(let step):
            selectBlocks(from: root, to: root, of: page.id)
            moveBlockSelection(by: step, extending: true)
        case .selectAllBlocks:
            selectAllBlocks(of: page.id)
        default:
            return false
        }
        return true
    }

    func selectAllBlocks(of id: UUID) {
        guard let blocks = page(id)?.visibleBlocks, let first = blocks.first, let last = blocks.last else { return }
        selectBlocks(from: first.id, to: last.id, of: id)
    }

    /// Dragging with the mouse. Returns false while the pointer stays in the starting block and selects text there.
    func dragSelection(from field: UUID, to point: NSPoint, in window: NSWindow, includesStart: Bool = false, of pageID: UUID) -> Bool {
        let id = target(for: pageID)
        guard let page = page(id), let root = root(of: field, in: page),
              let target = blockRows.block(at: point, in: window), page.index(of: target) != nil else { return false }
        if target == root, !includesStart {
            clearBlockSelection()
            return false
        }
        selectBlocks(from: root, to: target, of: id)
        return true
    }

    /// Shift-click: from the previous position to the clicked block.
    func extendSelection(from origin: UUID?, to field: UUID, of pageID: UUID) -> Bool {
        let id = target(for: pageID)
        guard let page = page(id), let target = root(of: field, in: page) else { return false }
        let current = blockSelection.flatMap { $0.pageID == id ? $0.anchor : nil }
        guard let start = current ?? origin.flatMap({ root(of: $0, in: page) }), current != nil || start != target else { return false }
        selectBlocks(from: start, to: target, of: id)
        return true
    }

    /// Arrow keys. When extending, the end skips blocks that are already selected as children.
    func moveBlockSelection(by step: Int, extending: Bool) {
        guard let selection = blockSelection, let page = page(selection.pageID), let range = selectedRange(in: page) else { return }
        let visible = page.visibleBlocks
        if !extending {
            let positions = visible.indices.filter { range.contains(page.index(of: visible[$0].id) ?? -1) }
            guard let edge = step < 0 ? positions.first : positions.last else { return }
            let next = visible[min(max(edge + step, 0), visible.count - 1)].id
            return selectBlocks(from: next, to: next, of: page.id)
        }
        guard var position = visible.firstIndex(where: { $0.id == selection.head }) else { return }
        while visible.indices.contains(position + step) {
            position += step
            if page.blockRange(from: selection.anchor, to: visible[position].id) != range {
                return selectBlocks(from: selection.anchor, to: visible[position].id, of: page.id)
            }
        }
    }

    /// Return and Esc: back to the text of the block reached last.
    func editSelectedBlock() {
        guard let selection = blockSelection, let page = page(selection.pageID) else { return }
        clearBlockSelection()
        if let block = page.blocks.first(where: { $0.id == selection.head }), let field = Self.lastField(in: [block]) {
            focus(field, of: page.id)
        }
    }

    // MARK: Commands

    private func changeSelection(_ change: (inout Page, Range<Int>) -> Void) {
        guard let id = blockSelection?.pageID else { return }
        mutate(id) { page in
            if let range = selectedRange(in: page) { change(&page, range) }
        }
    }

    func moveSelectedBlocks(by step: Int) { changeSelection { $0.moveBlocks($1, by: step) } }
    func indentSelectedBlocks() { changeSelection { $0.indentBlocks($1) } }
    func outdentSelectedBlocks() { changeSelection { $0.outdentBlocks($1) } }

    /// Selects the copies afterwards.
    func duplicateSelectedBlocks() {
        var copies: [UUID] = []
        changeSelection { page, range in copies = page.blocks[page.duplicateBlocks(range)].map(\.id) }
        selectInserted(copies)
    }

    private func selectInserted(_ ids: [UUID]) {
        if let id = blockSelection?.pageID, let first = ids.first, let last = ids.last { selectBlocks(from: first, to: last, of: id) }
    }

    /// Deletes the blocks in one step. Writing continues before them, otherwise after them.
    func deleteSelectedBlocks() {
        guard let old = blockSelection.flatMap({ page($0.pageID) }), let range = selectedRange(in: old) else { return }
        let selected = Set(old.blocks[range].map(\.id))
        let visible = old.visibleBlocks
        let before = visible.prefix { !selected.contains($0.id) }
        changeSelection { $0.removeBlocks($1) }
        clearBlockSelection()
        let after = page(old.id)?.visibleBlocks.dropFirst(before.count) ?? []
        focus(Self.lastField(in: before) ?? Self.firstField(in: after) ?? .title, of: old.id)
    }

    /// Dragging the grip: if the block belongs to the selection, the whole selection moves along.
    func dropBlock(_ source: UUID, _ edge: Page.DropEdge, _ targetID: UUID, of id: UUID) -> Bool {
        guard let page = page(id), let range = selectedRange(in: page), page.index(of: source).map(range.contains) == true
        else { return moveBlock(source, edge, targetID, of: id) }
        var moved = false
        mutate(id) { moved = $0.moveBlocks(range, edge, targetID) }
        return moved
    }

    // MARK: Pasteboard

    func copySelectedBlocks() {
        guard let page = blockSelection.flatMap({ page($0.pageID) }), let range = selectedRange(in: page) else { return }
        let blocks = page.excerpt(range)
        let text = MarkdownExporter.markdown(for: blocks, untitled: L("Ohne Titel")) { self.page($0)?.title }
        BlockClipboard(workspaceID: workspaceID, blocks: blocks).write(text: text)
    }

    /// Adds the formatting to copied text of a block.
    func addToClipboard(_ content: RichText) {
        var block = Block()
        block.content = content
        BlockClipboard(workspaceID: workspaceID, blocks: [block], isInline: true).add()
    }

    func cutSelectedBlocks() {
        copySelectedBlocks()
        deleteSelectedBlocks()
    }

    /// Inserts below the selection and does not replace it, so that nothing is lost.
    func pasteBelowSelection() {
        guard let page = blockSelection.flatMap({ page($0.pageID) }), let range = selectedRange(in: page) else { return }
        let new: [Block]
        if let clipboard = BlockClipboard.read() {
            new = blocks(from: clipboard)
        } else if let urls = BlockClipboard.pasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            let last = page.blocks[range.upperBound - 1].id
            Task { await addFiles(urls, .after(last), of: page.id) }
            return
        } else {
            let text = BlockClipboard.pasteboard.string(forType: .string) ?? ""
            new = MarkdownParser.blocks(from: text.replacingOccurrences(of: "\r\n", with: "\n"))
        }
        guard !new.isEmpty else { return }
        changeSelection { $0.insertBlocks(new, after: $1) }
        selectInserted(new.map(\.id))
    }

    /// Blocks with new IDs. Coming from another folder, images and files are missing.
    func blocks(from clipboard: BlockClipboard) -> [Block] {
        var blocks = clipboard.blocks.map { $0.withNewIDs() }
        if clipboard.workspaceID != workspaceID, blocks.contains(where: { $0.asset != nil }) {
            for index in blocks.indices { blocks[index].asset = nil }
            errorMessage = L("Bilder und Dateien liegen in einem anderen Ordner und wurden nicht mitkopiert. Ihre Blöcke sind leer eingefügt.")
        }
        return blocks
    }
}
