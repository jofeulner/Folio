import Foundation
import Testing
@testable import FolioCore

struct TextTableTests {
    private func block(_ rows: [[String]], header: Bool = true) -> Block {
        var block = Block(kind: .table)
        block.table = TextTable(rows.map { $0.map { RichText($0) } }, hasHeaderRow: header)
        return block
    }

    private func texts(_ table: TextTable?) -> [[String]] { table?.rows.map { $0.map(\.content.text) } ?? [] }

    @Test func editingKeepsTableRectangular() throws {
        var table = try #require(block([["a", "b"], ["c"]]).table)
        #expect(texts(table) == [["a", "b"], ["c", ""]])
        table.insertRow(at: 1)
        table.insertColumn(at: 0)
        #expect(texts(table) == [["", "a", "b"], ["", "", ""], ["", "c", ""]])
        table.moveColumn(at: 0, by: 1)
        table.moveRow(at: 2, by: -1)
        table.moveRow(at: 0, by: -1)
        #expect(texts(table) == [["a", "", "b"], ["c", "", ""], ["", "", ""]])
        table.fill([["1", "2"], ["3", "4"]], from: table.rows[2][2].id)
        #expect(texts(table) == [["a", "", "b", ""], ["c", "", "", ""], ["", "", "1", "2"], ["", "", "3", "4"]])
        for _ in 0..<9 {
            table.removeRow(at: 0)
            table.removeColumn(at: 0)
        }
        #expect(texts(table) == [["4"]])
    }

    @Test func fileRoundTripUsesVersionFive() throws {
        var page = Page(title: "T", blocks: [block([["Kopf ä", "B"], ["fett", ""]])])
        let cell = try #require(page.blocks[0].table?.rows[1][0].id)
        page.blocks[0].table?[cell] = RichText("fett", marks: [TextMark(start: 0, length: 4, style: .bold)])
        page.blocks[0].table?.hasHeaderColumn = true
        let data = try PageCodec.encode(page)
        #expect(try PageCodec.decode(data) == page && page.schemaVersion == 5)
        #expect(Page(title: "Ohne").schemaVersion == 2)

        let text = String(decoding: data, as: UTF8.self)
        func broken(_ old: String, _ new: String) -> Data { Data(text.replacingOccurrences(of: old, with: new).utf8) }
        #expect(throws: PageFormatError.invalidValue("schemaVersion")) { try PageCodec.decode(broken("\"schemaVersion\" : 5", "\"schemaVersion\" : 4")) }
        #expect(throws: PageFormatError.unknownFields(["farbe"])) { try PageCodec.decode(broken("\"headerRow\"", "\"farbe\" : 1, \"headerRow\"")) }
        #expect(throws: PageFormatError.invalidValue("marks")) { try PageCodec.decode(broken("\"length\" : 4", "\"length\" : 9")) }
        #expect(throws: PageFormatError.invalidValue("table")) { try PageCodec.decode(broken("\"kind\" : \"table\"", "\"kind\" : \"quote\"")) }
        let other = try #require(page.blocks[0].table?.rows[0][0].id)
        #expect(throws: PageFormatError.duplicateBlockID(cell)) { try PageCodec.decode(broken(other.uuidString, cell.uuidString)) }
    }

    @Test(arguments: [true, false])
    func markdownRoundTrip(header: Bool) throws {
        let original = block([["A|B", "zwei\nZeilen"], ["", "x"]], header: header)
        let text = MarkdownExporter.markdown(for: Page(title: "T", blocks: [original, Block(text: "Danach")]))
        #expect(text.contains("A\\|B | zwei<br>Zeilen"))
        // Pasted the same way as imported
        let pasted = MarkdownParser.blocks(from: text)
        #expect(pasted.map(\.kind) == [.heading1, .table, .paragraph])
        #expect(texts(pasted[1].table) == texts(original.table) && pasted[1].table?.hasHeaderRow == header)
    }

    @Test func recognizesOnlyRealTables() {
        #expect(MarkdownTable.cells("| a | b \\| c | |") == ["a", "b | c", ""])
        #expect(MarkdownTable.cells("a | b") == ["a", "b"])
        #expect(MarkdownParser.blocks(from: "a | b\n--- | ---\n1 | 2").map(\.kind) == [.table])
        #expect(MarkdownParser.blocks(from: "a | b\nkeine Tabelle").map(\.kind) == [.paragraph, .paragraph])
        #expect(MarkdownParser.blocks(from: "| a | b |\n|---|").map(\.kind) == [.paragraph, .paragraph])
        let large = "| a |\n| --- |\n" + (0..<1000).map { "| \($0) |" }.joined(separator: "\n")
        #expect(MarkdownParser.blocks(from: large).map(\.kind) == [.code])
    }

    @Test func linksAndSearchReachCells() throws {
        let target = Page(title: "Ziel")
        var page = Page(title: "Quelle", blocks: [block([["x", "Alt"]])])
        let cell = try #require(page.blocks[0].table?.rows[0][1].id)
        page.blocks[0].table?[cell] = RichText("Alt", marks: [TextMark(start: 0, length: 3, style: .link, value: PageLink.address(target.id))])
        #expect(Backlinks.index([page, target]) == [target.id: [page.id]])
        #expect(Backlinks.snippet(of: target.id, in: page) == "Alt")
        #expect(PageSearch.hits(for: "alt", in: [page, target]).map(\.pageID) == [page.id])
        page.blocks[0].refreshPageLinks { _ in "Ziel" }
        #expect(page.textBlock(cell)?.text == "Ziel")
    }

    @Test func convertingAndDuplicating() throws {
        var page = Page(blocks: [Block(text: "Text")])
        page.blocks[0].setKind(.table)
        #expect(page.blocks[0].text == "" && page.blocks[0].table?.cells.count == 6)
        _ = page.duplicateBlock(page.blocks[0].id)
        #expect(try PageCodec.decode(PageCodec.encode(page)) == page, "Kopierte Zellen brauchen eigene IDs")
        page.blocks[0].setKind(.paragraph)
        #expect(page.blocks[0].table == nil)
    }
}
