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
    /// Kopie für eine zweite Stelle. IDs sind auf einer Seite eindeutig, auch die der Zellen.
    public func withNewIDs() -> Block {
        var copy = self
        copy.id = UUID()
        copy.table = table?.withNewIDs()
        return copy
    }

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
    public mutating func indent(_ id: UUID) -> Bool { index(of: id).map { indentBlocks(subtree(at: $0)) } ?? false }

    @discardableResult
    public mutating func outdent(_ id: UUID) -> Bool { index(of: id).map { outdentBlocks(subtree(at: $0)) } ?? false }

    // MARK: Blockbefehle

    public enum DropEdge: Sendable { case before, after }

    /// Verschiebt einen Block samt Unterblöcken neben einen anderen.
    @discardableResult
    public mutating func moveBlock(_ id: UUID, _ edge: DropEdge, _ targetID: UUID) -> Bool {
        index(of: id).map { moveBlocks(subtree(at: $0), edge, targetID) } ?? false
    }

    /// Tauscht den Block mit seinem sichtbaren Nachbarn auf derselben Ebene.
    @discardableResult
    public mutating func moveBlock(_ id: UUID, by step: Int) -> Bool {
        index(of: id).map { moveBlocks(subtree(at: $0), by: step) } ?? false
    }

    public mutating func duplicateBlock(_ id: UUID) -> UUID? {
        index(of: id).map { blocks[duplicateBlocks(subtree(at: $0)).lowerBound].id }
    }

    public mutating func removeBlock(_ id: UUID) {
        if let index = index(of: id) { removeBlocks(subtree(at: index)) }
    }

    // MARK: Mehrere Blöcke

    /// Alles zwischen zwei Blöcken, auch die Unterblöcke am Ende.
    public func blockRange(from first: UUID, to last: UUID) -> Range<Int>? {
        guard let first = index(of: first), let last = index(of: last) else { return nil }
        let lower = min(first, last), upper = max(first, last)
        // Nur der letzte Block der flachsten Ebene kann Unterblöcke hinter dem Ende haben.
        let level = level(of: lower..<upper + 1)
        guard let root = blocks[lower...upper].lastIndex(where: { $0.indent == level }) else { return nil }
        return lower..<max(upper + 1, subtree(at: root).upperBound)
    }

    private func level(of range: Range<Int>) -> Int { blocks[range].map(\.indent).min() ?? 0 }

    /// Kopie des Bereichs, die links bündig beginnt.
    public func excerpt(_ range: Range<Int>) -> [Block] {
        var copy = Page(blocks: Array(blocks[range]))
        let level = level(of: range)
        for index in copy.blocks.indices { copy.blocks[index].indent -= level }
        copy.normalizeIndents()
        return copy.blocks
    }

    @discardableResult
    public mutating func indentBlocks(_ range: Range<Int>) -> Bool {
        guard range.lowerBound > 0, blocks[range.lowerBound].indent <= blocks[range.lowerBound - 1].indent else { return false }
        for index in range { blocks[index].indent += 1 }
        // In einem zugeklappten Toggle wären die Blöcke sonst plötzlich unsichtbar.
        for index in 0..<range.lowerBound where blocks[index].isCollapsed && subtree(at: index).contains(range.lowerBound) {
            blocks[index].isCollapsed = false
        }
        return true
    }

    @discardableResult
    public mutating func outdentBlocks(_ range: Range<Int>) -> Bool {
        guard blocks[range].contains(where: { $0.indent > 0 }) else { return false }
        for index in range { blocks[index].indent = max(blocks[index].indent - 1, 0) }
        normalizeIndents()
        return true
    }

    @discardableResult
    public mutating func moveBlocks(_ range: Range<Int>, _ edge: DropEdge, _ targetID: UUID) -> Bool {
        guard let target = index(of: targetID), !range.contains(target) else { return false }
        var moved = Array(blocks[range])
        let shift = blocks[target].indent - level(of: range)
        for position in moved.indices { moved[position].indent += shift }
        blocks.removeSubrange(range)
        guard let newTarget = index(of: targetID) else { return false }
        blocks.insert(contentsOf: moved, at: edge == .before ? newTarget : subtree(at: newTarget).upperBound)
        normalizeIndents()
        return true
    }

    @discardableResult
    public mutating func moveBlocks(_ range: Range<Int>, by step: Int) -> Bool {
        let level = level(of: range)
        if step > 0 {
            let next = range.upperBound
            guard next < blocks.count, blocks[next].indent == level else { return false }
            return moveBlocks(range, .after, blocks[next].id)
        }
        guard let previous = blocks[..<range.lowerBound].lastIndex(where: { $0.indent <= level }), blocks[previous].indent == level
        else { return false }
        return moveBlocks(range, .before, blocks[previous].id)
    }

    /// Liefert die Lage der Kopien.
    @discardableResult
    public mutating func duplicateBlocks(_ range: Range<Int>) -> Range<Int> {
        blocks.insert(contentsOf: blocks[range].map { $0.withNewIDs() }, at: range.upperBound)
        normalizeIndents()
        return range.upperBound..<range.upperBound + range.count
    }

    public mutating func removeBlocks(_ range: Range<Int>) {
        blocks.removeSubrange(range)
        if blocks.isEmpty { blocks = [Block()] }
        normalizeIndents()
    }

    /// Fügt Blöcke auf der Ebene des Bereichs dahinter ein und liefert ihre Lage.
    @discardableResult
    public mutating func insertBlocks(_ new: [Block], after range: Range<Int>) -> Range<Int> {
        let level = level(of: range)
        blocks.insert(contentsOf: new.map { block in
            var block = block
            block.indent += level
            return block
        }, at: range.upperBound)
        normalizeIndents()
        return range.upperBound..<range.upperBound + new.count
    }

    // MARK: Einfügen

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
