import Foundation
import Testing
@testable import FolioCore

struct PageMatchTests {
    @Test func findsEveryOccurrenceIgnoringCaseAndAccents() {
        var page = Page(title: "Höhe")
        page.blocks = [Block(text: "🏔️ Höhe und hohe"), Block(text: "nichts"), Block(kind: .code, text: "let HÖHE = 1")]
        let matches = page.matches(for: "höhe")
        #expect(matches.map(\.fieldID) == [page.blocks[0].id, page.blocks[0].id, page.blocks[2].id])
        #expect(matches.map { match in
            (page.textBlock(match.fieldID)!.text as NSString).substring(with: NSRange(match.range))
        } == ["Höhe", "hohe", "HÖHE"])
        #expect(page.matches(for: "").isEmpty)
    }

    @Test func searchesCellsButNoFileNamesOrLinkedPages() throws {
        var table = Block(kind: .table), text = TextTable()
        let cells = text.cells
        text[cells[1].id] = RichText("Gipfel")
        text[cells[2].id] = RichText("Gipfel")
        table.table = text
        var page = Page(title: "Test")
        page.blocks = [table, Block(kind: .file, text: "Gipfel.pdf"), Block(kind: .page, text: "Gipfel"), Block(kind: .divider), Block(text: "Gipfel")]
        #expect(page.matches(for: "gipfel").map(\.fieldID) == [cells[1].id, cells[2].id, page.blocks[4].id])
    }

    @Test func namesTheTogglesThatHideABlock() {
        func toggle(_ indent: Int, collapsed: Bool) -> Block {
            var block = Block(kind: .toggle, text: "Auf", indent: indent)
            block.isCollapsed = collapsed
            return block
        }
        var page = Page(title: "Test")
        page.blocks = [
            toggle(0, collapsed: true), toggle(1, collapsed: false), toggle(2, collapsed: true), Block(text: "innen", indent: 3),
            Block(text: "Geschwister", indent: 1), Block(text: "außen"),
        ]
        let ids = page.blocks.map(\.id)
        #expect(Set(page.collapsedToggles(hiding: ids[3])) == [ids[0], ids[2]])
        #expect(page.collapsedToggles(hiding: ids[4]) == [ids[0]])
        #expect(page.collapsedToggles(hiding: ids[5]).isEmpty && page.collapsedToggles(hiding: ids[0]).isEmpty)
    }
}
