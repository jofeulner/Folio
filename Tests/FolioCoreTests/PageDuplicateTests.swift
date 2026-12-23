import Foundation
import Testing
@testable import FolioCore

struct PageDuplicateTests {
    private func link(_ id: UUID) -> Block {
        Block(text: "Link", marks: [TextMark(start: 0, length: 4, style: .link, value: PageLink.address(id))])
    }

    @Test func copiesContentWithNewIDs() throws {
        var page = Page(parentID: UUID(), title: "Alt", position: 3)
        var table = Block(kind: .table), image = Block(kind: .image)
        table.table = TextTable()
        image.asset = "bild.png"
        page.blocks = [Block(kind: .heading1, text: "Text"), table, image]
        page.icon = "🏔️"
        page.cover = PageCover(asset: "cover.png")
        page.isFavorite = true
        let copy = try #require(Page.duplicates(of: page.id, title: "Neu", in: [page]).first)
        #expect(copy.title == "Neu" && copy.parentID == page.parentID && copy.icon == page.icon && copy.cover == page.cover)
        #expect(!copy.isFavorite && copy.id != page.id && copy.revision != page.revision)
        #expect(copy.blocks.map(\.kind) == page.blocks.map(\.kind) && copy.blocks[2].asset == "bild.png")
        let ids = { (page: Page) in Set(page.blocks.map(\.id) + page.blocks.flatMap { $0.table?.cells.map(\.id) ?? [] }) }
        #expect(ids(copy).isDisjoint(with: ids(page)) && ids(copy).count == ids(page).count)
    }

    @Test func redirectsLinksWithinTheCopy() throws {
        let outside = Page(title: "Außen")
        var top = Page(title: "Oben"), child = Page(title: "Kind", position: 1), trashed = Page(title: "Weg", position: 2)
        child.parentID = top.id
        trashed.parentID = top.id
        trashed.trashedAt = Date(timeIntervalSince1970: 0)
        var grandchild = Page(parentID: child.id, title: "Enkel")
        var block = Block(kind: .page), table = Block(kind: .table), text = TextTable()
        block.pageID = child.id
        text[text.cells[0].id] = link(top.id).content
        table.table = text
        top.blocks = [block, link(grandchild.id), link(outside.id), table]
        grandchild.blocks = [link(top.id)]
        let copies = Page.duplicates(of: top.id, title: "Kopie", in: [outside, trashed, grandchild, child, top])
        #expect(copies.map(\.title).sorted() == ["Enkel", "Kind", "Kopie"] && copies.first?.title == "Kopie")
        let newTop = try #require(copies.first), newChild = try #require(copies.first { $0.title == "Kind" })
        let newGrandchild = try #require(copies.first { $0.title == "Enkel" })
        #expect(newChild.parentID == newTop.id && newGrandchild.parentID == newChild.id && newChild.position == 1)
        #expect(newTop.linkTargets == [newChild.id, newGrandchild.id, outside.id, newTop.id])
        #expect(newGrandchild.linkTargets == [newTop.id])
    }

    @Test func databasesKeepValuesAndPointToTheirCopies() throws {
        let otherDatabase = UUID(), otherEntry = UUID()
        var page = Page(title: "Datenbank")
        let own = DatabaseProperty(name: "Eigene", kind: .relation, databaseID: page.id)
        let reverse = DatabaseProperty(name: "Zurück", kind: .reverse, databaseID: page.id, relationID: own.id)
        let other = DatabaseProperty(name: "Andere", kind: .relation, databaseID: otherDatabase)
        var first = Page(parentID: page.id, title: "Eins"), second = Page(parentID: page.id, title: "Zwei")
        var view = SavedView(name: "Tabelle", layout: .table)
        view.filters = [ViewFilter(propertyID: own.id, condition: .equals, value: .select(second.id))]
        page.database = Database(properties: [own, reverse, other], views: [view])
        first.values = [own.id: .relation([second.id]), other.id: .relation([otherEntry])]
        second.values = [own.id: .relation([first.id])]
        let copies = Page.duplicates(of: page.id, title: "Kopie", in: [page, first, second])
        let database = try #require(copies.first?.database), one = try #require(copies.first { $0.title == "Eins" })
        let two = try #require(copies.first { $0.title == "Zwei" })
        #expect(database.properties.map(\.id) == [own.id, reverse.id, other.id])
        #expect(database.properties.map(\.databaseID) == [copies[0].id, copies[0].id, otherDatabase])
        #expect(database.views[0].filters?[0].value == .select(two.id))
        #expect(one.values == [own.id: .relation([two.id]), other.id: .relation([otherEntry])])
        #expect(try PageCodec.decode(PageCodec.encode(copies[0])) == copies[0])
    }

    @Test func unknownAndCyclicPagesGiveNoCopy() {
        var one = Page(title: "Eins"), two = Page(title: "Zwei")
        one.parentID = two.id
        two.parentID = one.id
        #expect(Page.duplicates(of: one.id, title: "Kopie", in: [one, two]).isEmpty)
        #expect(Page.duplicates(of: UUID(), title: "Kopie", in: [one]).isEmpty)
    }

    @Test func parentsComeBeforeTheirChildren() {
        var pages = [Page(title: "0")]
        for index in 1..<40 { pages.append(Page(parentID: pages[(index - 1) / 2].id, title: "\(index)")) }
        var known: Set<UUID> = []
        for (index, copy) in Page.duplicates(of: pages[0].id, title: "Kopie", in: pages.shuffled()).enumerated() {
            #expect(index == 0 || copy.parentID.map(known.contains) == true)
            known.insert(copy.id)
        }
        #expect(known.count == 40)
    }
}
