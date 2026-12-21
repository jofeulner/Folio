import Foundation

/// Cursorposition nach einer Blockoperation, in UTF-16-Einheiten wie bei NSTextView.
public struct BlockCaret: Equatable, Sendable {
    public let blockID: UUID
    public let utf16Offset: Int

    public init(blockID: UUID, utf16Offset: Int) {
        self.blockID = blockID
        self.utf16Offset = utf16Offset
    }
}

extension Block {
    public mutating func setKind(_ newKind: BlockKind) {
        checked = newKind == .task ? (checked ?? false) : nil
        if newKind == .code { content = RichText(text) }
        if newKind == .callout { icon = icon ?? "💡" } else { icon = nil }
        if newKind != .toggle { isCollapsed = false }
        if newKind != .code { language = nil }
        if newKind != kind { asset = nil }
        if newKind != .file { fileSize = nil }
        if newKind != .page { pageID = nil }
        if newKind == .table { content = RichText() }
        table = newKind == .table ? table ?? TextTable() : nil
        kind = newKind
    }
}

extension Page {
    // MARK: Struktur

    public func index(of id: UUID) -> Int? { blocks.firstIndex { $0.id == id } }

    /// Der Block und alle Blöcke darunter.
    public func subtree(at index: Int) -> Range<Int> {
        var end = index + 1
        while end < blocks.count, blocks[end].indent > blocks[index].indent { end += 1 }
        return index..<end
    }

    /// Alle Blöcke außer denen in zugeklappten Toggles.
    public var visibleBlocks: [Block] {
        var collapsedIndent: Int?
        return blocks.filter { block in
            if let limit = collapsedIndent {
                if block.indent > limit { return false }
                collapsedIndent = nil
            }
            if block.kind == .toggle, block.isCollapsed { collapsedIndent = block.indent }
            return true
        }
    }

    /// Nummern der nummerierten Listenpunkte.
    public var listNumbers: [UUID: Int] {
        var counters: [Int: Int] = [:]
        var result: [UUID: Int] = [:]
        for block in blocks {
            for level in counters.keys where level > block.indent { counters[level] = nil }
            if block.kind == .numbered {
                counters[block.indent, default: 0] += 1
                result[block.id] = counters[block.indent]
            } else {
                counters[block.indent] = nil
            }
        }
        return result
    }

    /// Kein Block darf mehr als eine Stufe tiefer liegen als sein Vorgänger.
    private mutating func normalizeIndents() {
        var limit = 0
        for index in blocks.indices {
            blocks[index].indent = min(blocks[index].indent, limit)
            limit = blocks[index].indent + 1
        }
    }

    // MARK: Tasten

    /// Verhalten der Returntaste.
    public mutating func splitBlock(_ id: UUID, atUTF16 offset: Int) -> BlockCaret? {
        guard let index = index(of: id) else { return nil }
        let block = blocks[index]
        if block.text.isEmpty, block.kind.isList || block.kind == .quote || block.kind == .callout {
            if block.indent > 0 { outdent(id) } else { blocks[index].setKind(.paragraph) }
            return BlockCaret(blockID: id, utf16Offset: 0)
        }
        let following: BlockKind = block.kind.isList ? block.kind : .paragraph
        if offset <= 0, !block.text.isEmpty {
            blocks.insert(Block(kind: following, indent: block.indent), at: index)
            return BlockCaret(blockID: id, utf16Offset: 0)
        }
        let cut = min(max(offset, 0), block.content.length)
        var next = Block(kind: following, indent: block.indent)
        next.content = block.content.slice(cut..<block.content.length)
        next.color = block.kind.isList || block.kind == .paragraph ? block.color : nil
        var target = index + 1
        if block.kind == .image {
            // Die Bildunterschrift bleibt ganz, darunter beginnt ein neuer Absatz.
            next.content = RichText()
        } else {
            blocks[index].content = block.content.slice(0..<cut)
        }
        if block.kind == .toggle {
            if block.isCollapsed {
                target = subtree(at: index).upperBound
            } else {
                next.setKind(.paragraph)
                next.indent += 1
            }
        }
        blocks.insert(next, at: target)
        return BlockCaret(blockID: next.id, utf16Offset: 0)
    }

    /// Rücktaste am Blockanfang: zum Absatz machen, dann ausrücken, dann mit dem vorherigen Block verbinden.
    public mutating func deleteBackwardAtStart(of id: UUID) -> BlockCaret? {
        guard let index = index(of: id) else { return nil }
        let block = blocks[index]
        if block.kind != .paragraph, block.kind != .image {
            blocks[index].setKind(.paragraph)
            return BlockCaret(blockID: id, utf16Offset: 0)
        }
        if block.indent > 0 {
            outdent(id)
            return BlockCaret(blockID: id, utf16Offset: 0)
        }
        guard block.kind == .paragraph else { return nil }
        let visible = visibleBlocks
        guard let position = visible.firstIndex(where: { $0.id == id }), position > 0,
              let previous = self.index(of: visible[position - 1].id) else { return nil }
        switch blocks[previous].kind {
        case .divider:
            blocks.remove(at: previous)
            normalizeIndents()
            return BlockCaret(blockID: id, utf16Offset: 0)
        case .image, .page, .table, .file:
            guard block.text.isEmpty, blocks[previous].kind == .image else { return nil }
        default:
            break
        }
        let offset = blocks[previous].content.length
        blocks[previous].content = blocks[previous].content + block.content
        blocks.remove(at: index)
        normalizeIndents()
        return BlockCaret(blockID: blocks[previous].id, utf16Offset: offset)
    }

    /// Rückt den Block samt Unterblöcken ein.
    @discardableResult
    public mutating func indent(_ id: UUID) -> Bool {
        guard let index = index(of: id), index > 0, blocks[index].indent <= blocks[index - 1].indent else { return false }
        for position in subtree(at: index) { blocks[position].indent += 1 }
        return true
    }

    @discardableResult
    public mutating func outdent(_ id: UUID) -> Bool {
        guard let index = index(of: id), blocks[index].indent > 0 else { return false }
        for position in subtree(at: index) { blocks[position].indent -= 1 }
        return true
    }

    // MARK: Blockbefehle

    public enum DropEdge: Sendable { case before, after }

    /// Verschiebt einen Block samt Unterblöcken neben einen anderen.
    @discardableResult
    public mutating func moveBlock(_ id: UUID, _ edge: DropEdge, _ targetID: UUID) -> Bool {
        guard let source = index(of: id), let target = index(of: targetID) else { return false }
        let range = subtree(at: source)
        guard !range.contains(target) else { return false }
        var moved = Array(blocks[range])
        let shift = blocks[target].indent - blocks[source].indent
        for position in moved.indices { moved[position].indent += shift }
        blocks.removeSubrange(range)
        guard let newTarget = index(of: targetID) else { return false }
        blocks.insert(contentsOf: moved, at: edge == .before ? newTarget : subtree(at: newTarget).upperBound)
        normalizeIndents()
        return true
    }

    /// Tauscht den Block mit seinem sichtbaren Nachbarn auf derselben Ebene.
    @discardableResult
    public mutating func moveBlock(_ id: UUID, by step: Int) -> Bool {
        guard let source = index(of: id) else { return false }
        let level = blocks[source].indent
        if step > 0 {
            let next = subtree(at: source).upperBound
            guard next < blocks.count, blocks[next].indent == level else { return false }
            return moveBlock(id, .after, blocks[next].id)
        }
        guard let previous = blocks[..<source].lastIndex(where: { $0.indent <= level }), blocks[previous].indent == level
        else { return false }
        return moveBlock(id, .before, blocks[previous].id)
    }

    public mutating func duplicateBlock(_ id: UUID) -> UUID? {
        guard let index = index(of: id) else { return nil }
        let range = subtree(at: index)
        let copies = blocks[range].map { block in
            var copy = block
            copy.id = UUID()
            copy.table = block.table?.withNewIDs()
            return copy
        }
        blocks.insert(contentsOf: copies, at: range.upperBound)
        return copies.first?.id
    }

    public mutating func removeBlock(_ id: UUID) {
        guard let index = index(of: id) else { return }
        blocks.removeSubrange(subtree(at: index))
        if blocks.isEmpty { blocks = [Block()] }
        normalizeIndents()
    }

    /// Fügt nach dem Block und seinen Unterblöcken ein.
    public mutating func insert(_ block: Block, after id: UUID) {
        guard let index = index(of: id) else { return }
        var block = block
        block.indent = blocks[index].indent
        blocks.insert(block, at: subtree(at: index).upperBound)
    }

    /// Fügt mehrere Blöcke an der Cursorposition ein. Der erste ersetzt einen leeren Block.
    public mutating func paste(_ pasted: [Block], into id: UUID, atUTF16 offset: Int) -> BlockCaret? {
        guard let index = index(of: id), var last = pasted.last else { return nil }
        let block = blocks[index]
        let base = block.indent
        var inserted = pasted
        for position in inserted.indices { inserted[position].indent += base }
        let tail = block.content.slice(offset..<max(offset, block.content.length))
        let caretOffset: Int
        if last.kind.hasText {
            caretOffset = last.content.length
            last.content = last.content + tail
            inserted[inserted.count - 1].content = last.content
        } else {
            let rest = Block(indent: base)
            inserted.append(rest)
            inserted[inserted.count - 1].content = tail
            caretOffset = 0
        }
        if block.content.slice(0..<offset).text.isEmpty {
            blocks.remove(at: index)
            blocks.insert(contentsOf: inserted, at: index)
        } else {
            blocks[index].content = block.content.slice(0..<offset)
            blocks.insert(contentsOf: inserted, at: index + 1)
        }
        normalizeIndents()
        return BlockCaret(blockID: inserted[inserted.count - 1].id, utf16Offset: caretOffset)
    }
}
