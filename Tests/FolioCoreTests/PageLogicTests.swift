import Foundation
import Testing
@testable import FolioCore

struct PageTreeTests {
    @Test func sortsSiblingsByTitleThenID() {
        let low = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let high = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let tree = PageTree(pages: [
            Page(title: "Zebra"), Page(id: high, title: "Gleich"), Page(id: low, title: "Gleich"),
        ])
        #expect(tree.roots.map(\.title) == ["Gleich", "Gleich", "Zebra"])
        #expect(tree.roots.prefix(2).map(\.id) == [low, high])
    }

    @Test func separatesOrphansWithTheirChildren() {
        let orphan = Page(parentID: UUID(), title: "Waise")
        let child = Page(parentID: orphan.id, title: "Kind")
        let tree = PageTree(pages: [Page(title: "Wurzel"), orphan, child])
        #expect(tree.roots.map(\.title) == ["Wurzel"])
        #expect(tree.orphans.map(\.title) == ["Waise"])
        #expect(tree.orphans.first?.children.map(\.title) == ["Kind"])
    }

    @Test func cyclesTerminateAndStayVisible() {
        let a = UUID(), b = UUID(), own = UUID()
        let tree = PageTree(pages: [
            Page(id: a, parentID: b, title: "A"),
            Page(id: b, parentID: a, title: "B"),
            Page(parentID: a, title: "C hängt am Zyklus"),
            Page(id: own, parentID: own, title: "Selbst"),
        ])
        #expect(tree.roots.isEmpty && tree.orphans.isEmpty)
        #expect(tree.cyclic.map(\.title) == ["A", "B", "C hängt am Zyklus", "Selbst"])
    }
}

struct PageOrganizationTests {
    @Test func trashHidesWholeSubtree() {
        var parent = Page(title: "Weg")
        parent.trashedAt = Date(timeIntervalSince1970: 0)
        let child = Page(parentID: parent.id, title: "Kind")
        let pages = [parent, child, Page(title: "Da")]
        let tree = PageTree(pages: pages)
        #expect(tree.roots.map(\.title) == ["Da"] && tree.orphans.isEmpty)
        #expect(PageTree.trashedIDs(in: pages) == [parent.id, child.id])
        #expect(PageSearch.hits(for: "Kind", in: pages).isEmpty)
    }

    @Test func positionWinsOverTitle() {
        #expect(PageTree(pages: [Page(title: "A", position: 2), Page(title: "B", position: 1)]).roots.map(\.title) == ["B", "A"])
    }

    @Test func subtreeEndsAtCycles() {
        let a = UUID(), b = UUID()
        #expect(PageTree.subtreeIDs(of: a, in: [Page(id: a, parentID: b), Page(id: b, parentID: a)]) == [a, b])
    }
}

struct RichTextTests {
    @Test func togglingMergesAndSplits() {
        let text = RichText("eins zwei").toggling(.bold, in: 0..<4).toggling(.bold, in: 4..<9)
        #expect(text.marks == [TextMark(start: 0, length: 9, style: .bold)])
        let cut = text.toggling(.bold, in: 2..<3)
        #expect(cut.marks.map(\.start) == [0, 3] && !cut.covers(0..<9, with: .bold))
    }

    @Test func sliceAndJoinAreInverse() {
        let text = RichText("Grüße👋Welt").setting(.color, value: "red", in: 3..<9).setting(.italic, in: 0..<11)
        #expect(text.slice(0..<7) + text.slice(7..<11) == text)
    }

    @Test func colorReplacesColor() {
        let text = RichText("abc").setting(.color, value: "red", in: 0..<3).setting(.color, value: "blue", in: 1..<2)
        #expect(text.marks.map(\.value) == ["red", "blue", "red"])
    }
}

struct PageSearchTests {
    @Test func ignoresCaseInTitlesAndBlocks() {
        let byTitle = Page(title: "ÜBERSICHT")
        let byBlock = Page(title: "Anderes", blocks: [Block(text: "eine kleine Übersicht")])
        let hits = PageSearch.hits(for: " übersicht ", in: [byBlock, byTitle, Page(title: "Nein")])
        #expect(hits.map(\.pageID) == [byTitle.id, byBlock.id])
        #expect(hits[1].snippet == "eine kleine Übersicht")
    }

    @Test func emptyQueryHasNoHits() {
        #expect(PageSearch.hits(for: "  ", in: [Page(title: "A")]).isEmpty)
    }
}

struct MarkdownExporterTests {
    @Test func exportsAllKinds() {
        let page = Page(title: "Reise", blocks: [
            Block(kind: .heading2, text: "Abfahrt\nfrüh"),
            Block(text: "Erste Zeile\nZweite Zeile"),
            Block(text: ""),
            Block(kind: .task, text: "Zug buchen", checked: false),
            Block(kind: .task, text: "Packen\nSchuhe", checked: true),
            Block(text: "Ende"),
        ])
        #expect(MarkdownExporter.markdown(for: page) == """
        # Reise

        ## Abfahrt früh

        Erste Zeile
        Zweite Zeile

        - [ ] Zug buchen
        - [x] Packen
          Schuhe

        Ende

        """)
    }
}

struct MarkdownBlockTests {
    @Test func exportsNotionBlocksAndMarks() {
        var callout = Block(kind: .callout, text: "Achtung"); callout.icon = "💡"
        var image = Block(kind: .image, text: "Bild"); image.asset = "a.png"
        let marked = Block(text: "fett kursiv", marks: [
            TextMark(start: 0, length: 11, style: .bold), TextMark(start: 5, length: 6, style: .italic),
        ])
        let page = Page(title: "T", blocks: [
            Block(kind: .bulleted, text: "a"), Block(kind: .numbered, text: "b", indent: 1),
            Block(kind: .numbered, text: "c", indent: 1), Block(kind: .quote, text: "q"), callout,
            Block(kind: .code, text: "x\ny"), Block(kind: .divider), image, marked,
        ])
        #expect(MarkdownExporter.markdown(for: page) == """
        # T

        - a
            1. b
            2. c

        > q

        > 💡 Achtung

        ```
        x
        y
        ```

        ---

        ![Bild](<Assets/a.png>)

        **fett *kursiv***

        """)
    }

    @Test func parsesPastedMarkdown() {
        let blocks = MarkdownParser.blocks(from: "# Kopf\n\nText\n- a\n  - b\n1. eins\n- [x] fertig\n> Zitat\n---\n```swift\nlet a\n\nb\n```")
        #expect(blocks.map(\.kind) == [.heading1, .paragraph, .bulleted, .bulleted, .numbered, .task, .quote, .divider, .code])
        #expect(blocks[3].indent == 1 && blocks[5].checked == true)
        #expect(blocks[8].text == "let a\n\nb")
    }

    @Test func shortcutsNeedTrailingSpace() {
        #expect(MarkdownParser.shortcut(in: "#") == nil)
        #expect(MarkdownParser.shortcut(in: "## x")?.kind == .heading2)
        #expect(MarkdownParser.shortcut(in: "12. ")?.length == 4)
        #expect(MarkdownParser.shortcut(in: "2026 war") == nil)
    }
}

struct PageEditingTests {
    private let nested = Page(blocks: [
        Block(kind: .toggle, text: "A"), Block(text: "A1", indent: 1), Block(text: "A2", indent: 2), Block(text: "B"),
    ])

    @Test func collapsedToggleHidesSubtree() {
        var page = nested
        page.blocks[0].isCollapsed = true
        #expect(page.visibleBlocks.map(\.text) == ["A", "B"])
        // Return überspringt den verborgenen Inhalt, Rücktaste verbindet mit dem sichtbaren Vorgänger.
        _ = page.splitBlock(page.blocks[0].id, atUTF16: 1)
        #expect(page.blocks.map(\.text) == ["A", "A1", "A2", "", "B"])
        #expect(page.blocks[3].kind == .toggle)
    }

    @Test func movingKeepsSubtreeTogether() {
        var page = nested
        let moved = page.moveBlock(page.blocks[0].id, .after, page.blocks[3].id)
        #expect(moved && page.blocks.map(\.text) == ["B", "A", "A1", "A2"])
        #expect(page.blocks.map(\.indent) == [0, 0, 1, 2])
        let intoItself = page.moveBlock(page.blocks[1].id, .before, page.blocks[3].id)
        #expect(!intoItself)
        let up = page.moveBlock(page.blocks[1].id, by: -1)
        #expect(up && page.blocks.map(\.text) == ["A", "A1", "A2", "B"])
    }

    @Test func indentFollowsPreviousBlock() {
        var page = nested
        let b = page.blocks[3].id, a = page.blocks[0].id
        let first = page.indent(b), second = page.indent(b), third = page.indent(b), fourth = page.indent(b)
        #expect(first && second && third && !fourth && page.blocks[3].indent == 3)
        let top = page.indent(a)
        #expect(!top)
    }

    @Test func numbersRestartAfterInterruption() {
        let page = Page(blocks: [
            Block(kind: .numbered), Block(kind: .numbered, indent: 1), Block(kind: .numbered),
            Block(), Block(kind: .numbered),
        ])
        #expect(page.blocks.map { page.listNumbers[$0.id] } == [1, 1, 2, nil, 1])
    }

    @Test func splitAndMergeKeepFormatting() {
        let content = RichText("fettnormal").setting(.bold, in: 0..<4)
        var page = Page(blocks: [Block(text: content.text, marks: content.marks)])
        let id = page.blocks[0].id
        _ = page.splitBlock(id, atUTF16: 2)
        #expect(page.blocks.map(\.content.marks.count) == [1, 1])
        _ = page.deleteBackwardAtStart(of: page.blocks[1].id)
        #expect(page.blocks.map(\.content) == [content])
    }

    @Test func pastingKeepsTextAroundCaret() {
        var page = Page(blocks: [Block(text: "vorn hinten")])
        let caret = page.paste(MarkdownParser.blocks(from: "- a\n- b"), into: page.blocks[0].id, atUTF16: 5)
        #expect(page.blocks.map(\.text) == ["vorn ", "a", "bhinten"])
        #expect(caret == BlockCaret(blockID: page.blocks[2].id, utf16Offset: 1))
    }

    /// Blöcke aus Einrückung und Text, etwa "1b".
    private func outline(_ entries: String...) -> Page {
        Page(blocks: entries.map { Block(kind: .bulleted, text: String($0.dropFirst()), indent: Int(String($0.first!))!) })
    }
    private func outline(of blocks: [Block]) -> [String] { blocks.map { "\($0.indent)\($0.text)" } }

    @Test func rangeIncludesSubtreesOfBothEnds() {
        let page = outline("0a", "1b", "2c", "0d", "1e", "0f")
        func range(_ first: Int, _ last: Int) -> Range<Int>? { page.blockRange(from: page.blocks[first].id, to: page.blocks[last].id) }
        #expect(range(0, 0) == 0..<3 && range(1, 1) == 1..<3 && range(2, 3) == 2..<5)
        #expect(range(3, 0) == 0..<5 && range(5, 5) == 5..<6)
        #expect(page.blockRange(from: UUID(), to: page.blocks[0].id) == nil)
        #expect(outline(of: page.excerpt(1..<3)) == ["0b", "1c"])
        // Beginnt der Bereich tiefer als er weitergeht, rückt nur der Anfang nach links.
        #expect(outline(of: page.excerpt(2..<5)) == ["0c", "0d", "1e"])
    }

    @Test func severalBlocksMoveTogether() {
        var page = outline("0a", "0b", "1c", "0d", "0e")
        page.moveBlocks(1..<4, by: 1)
        #expect(outline(of: page.blocks) == ["0a", "0e", "0b", "1c", "0d"])
        #expect(page.moveBlocks(2..<5, by: 1) == false)
        page.moveBlocks(2..<5, by: -1)
        #expect(outline(of: page.blocks) == ["0a", "0b", "1c", "0d", "0e"])
        #expect(page.moveBlocks(1..<4, .after, page.blocks[2].id) == false)
        page.moveBlocks(3..<5, .before, page.blocks[2].id)
        #expect(outline(of: page.blocks) == ["0a", "0b", "1d", "1e", "1c"])
    }

    @Test func severalBlocksIndentDuplicateAndDisappear() {
        var page = outline("0a", "0b", "1c", "0d")
        #expect(page.indentBlocks(0..<2) == false)
        page.indentBlocks(1..<4)
        #expect(outline(of: page.blocks) == ["0a", "1b", "2c", "1d"])
        page.outdentBlocks(1..<4)
        #expect(outline(of: page.blocks) == ["0a", "0b", "1c", "0d"] && page.outdentBlocks(3..<4) == false)
        #expect(page.duplicateBlocks(1..<3) == 3..<5)
        #expect(outline(of: page.blocks) == ["0a", "0b", "1c", "0b", "1c", "0d"] && Set(page.blocks.map(\.id)).count == 6)
        page.removeBlocks(1..<5)
        #expect(outline(of: page.blocks) == ["0a", "0d"])
        #expect(page.insertBlocks([Block(text: "x"), Block(text: "y", indent: 1)], after: 0..<1) == 1..<3)
        #expect(outline(of: page.blocks) == ["0a", "0x", "1y", "0d"])
        page.removeBlocks(0..<4)
        #expect(page.blocks.count == 1 && page.blocks[0].text.isEmpty)
    }

    @Test func blocksExportWithoutHeading() {
        let bold = Block(kind: .bulleted, text: "fett", marks: [TextMark(start: 0, length: 4, style: .bold)])
        #expect(MarkdownExporter.markdown(for: [bold, Block(kind: .bulleted, text: "b", indent: 1), Block(text: "Ende")])
            == "- **fett**\n    - b\n\nEnde")
    }

    @Test func duplicateGetsNewIDs() {
        var page = nested
        _ = page.duplicateBlock(page.blocks[0].id)
        #expect(page.blocks.map(\.text) == ["A", "A1", "A2", "A", "A1", "A2", "B"])
        #expect(Set(page.blocks.map(\.id)).count == 7)
    }

    @Test func splitKeepsAllCharacters() {
        var page = Page(blocks: [Block(text: "Grüße👋Welt")])
        let offset = ("Grüße👋" as NSString).length
        let caret = page.splitBlock(page.blocks[0].id, atUTF16: offset)
        #expect(page.blocks.map(\.text) == ["Grüße👋", "Welt"])
        #expect(caret == BlockCaret(blockID: page.blocks[1].id, utf16Offset: 0))
    }

    @Test func splitChoosesFollowingKind() {
        var page = Page(blocks: [Block(kind: .task, text: "Eins", checked: true)])
        _ = page.splitBlock(page.blocks[0].id, atUTF16: 4)
        #expect(page.blocks[1].kind == .task && page.blocks[1].checked == false)
        #expect(page.blocks[0].checked == true)

        page = Page(blocks: [Block(kind: .heading2, text: "Kopf")])
        _ = page.splitBlock(page.blocks[0].id, atUTF16: 4)
        #expect(page.blocks.map(\.kind) == [.heading2, .paragraph])
    }

    @Test func splitAtStartInsertsAbove() {
        let heading = Block(kind: .heading2, text: "Kopf")
        var page = Page(blocks: [heading])
        let caret = page.splitBlock(heading.id, atUTF16: 0)
        #expect(page.blocks.map(\.text) == ["", "Kopf"])
        #expect(page.blocks[1] == heading)
        #expect(caret?.blockID == heading.id)
    }

    @Test func returnInEmptyTaskEndsList() {
        var page = Page(blocks: [Block(kind: .task, text: "", checked: false)])
        _ = page.splitBlock(page.blocks[0].id, atUTF16: 0)
        #expect(page.blocks.count == 1)
        #expect(page.blocks[0].kind == .paragraph && page.blocks[0].checked == nil)
    }

    @Test func backspaceFirstResetsKindThenMerges() {
        var page = Page(blocks: [Block(text: "Ä1"), Block(kind: .heading2, text: "zwei")])
        let second = page.blocks[1].id
        let reset = page.deleteBackwardAtStart(of: second)
        #expect(reset == BlockCaret(blockID: second, utf16Offset: 0))
        #expect(page.blocks[1].kind == .paragraph)
        let merged = page.deleteBackwardAtStart(of: second)
        #expect(merged == BlockCaret(blockID: page.blocks[0].id, utf16Offset: 2))
        #expect(page.blocks.map(\.text) == ["Ä1zwei"])
        let atTop = page.deleteBackwardAtStart(of: page.blocks[0].id)
        #expect(atTop == nil)
    }
}
