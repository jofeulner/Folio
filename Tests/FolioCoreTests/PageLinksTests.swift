import Foundation
import Testing
@testable import FolioCore

struct PageLinksTests {
    private func link(_ title: String, _ id: UUID) -> RichText {
        RichText(title, marks: [TextMark(start: 0, length: (title as NSString).length, style: .link, value: PageLink.address(id))])
    }

    @Test func addressRoundTrip() {
        let id = UUID()
        #expect(PageLink.pageID(PageLink.address(id)) == id)
        #expect(PageLink.pageID("https://example.org") == nil && PageLink.pageID("folio:page/quatsch") == nil)
    }

    @Test func refreshReplacesTitlesAndKeepsFormatting() {
        let a = UUID(), b = UUID(), missing = UUID()
        let content = (RichText("Siehe ") + link("Alt", a) + RichText(" und ") + link("🗂 B", b) + RichText(", ") + link("Weg", missing))
            .setting(.bold, in: 0..<9)
        let fresh = content.refreshingPageLinks { [a: "📦 Neuer Titel", b: "B"][$0] }
        #expect(fresh.text == "Siehe 📦 Neuer Titel und B, Weg")
        let title = 6..<(6 + ("📦 Neuer Titel" as NSString).length)
        #expect(fresh.covers(title, with: .bold) && fresh.covers(title, with: .link, value: PageLink.address(a)))
        #expect(!fresh.covers(title.upperBound..<title.upperBound + 1, with: .bold))
        #expect(fresh.refreshingPageLinks { _ in nil } == fresh)
    }

    @Test func linksStayInFormatTwo() throws {
        let page = Page(title: "A", blocks: [Block(text: "B", marks: link("B", UUID()).marks)])
        let data = try PageCodec.encode(page)
        #expect(page.schemaVersion == 2)
        #expect(try PageCodec.decode(data) == page)
    }

    @Test func backlinksSkipTrashSelfAndParentBlock() {
        let target = Page(title: "Ziel")
        func source(_ body: (inout Page) -> Void = { _ in }) -> Page {
            var block = Block()
            block.content = RichText("Zu ") + link("Ziel", target.id)
            var page = Page(blocks: [block])
            body(&page)
            return page
        }
        let normal = source(), trashed = source { $0.trashedAt = Date() }
        var child = target
        var pageBlock = Block(kind: .page)
        pageBlock.pageID = target.id
        let parent = Page(title: "Eltern", blocks: [pageBlock]), other = Page(title: "Andere", blocks: [pageBlock])
        child.parentID = parent.id
        child.blocks = source().blocks
        let index = Backlinks.index([child, normal, trashed, parent, other])
        #expect(index == [target.id: [normal.id, other.id]])
        #expect(Backlinks.snippet(of: target.id, in: normal) == "Zu Ziel")
        #expect(Backlinks.snippet(of: target.id, in: other) == nil)
    }

    @Test func exportWritesCurrentTitleAsText() {
        let id = UUID()
        var block = Block()
        block.content = RichText("Siehe ") + link("Alt", id)
        let text = MarkdownExporter.markdown(for: Page(title: "A", blocks: [block])) { $0 == id ? "Neu" : nil }
        #expect(text == "# A\n\nSiehe Neu\n")
    }

    @Test func measuresThousandPages() {
        let ids = (0..<1000).map { _ in UUID() }
        let pages = ids.enumerated().map { index, id in
            Page(id: id, title: "Seite \(index)", blocks: (0..<30).map { number in
                var block = Block(text: "Text \(number)")
                if number % 10 == 0 { block.content = RichText("Zu ") + link("Seite", ids[(index + number + 1) % 1000]) }
                return block
            })
        }
        let time = ContinuousClock().measure { #expect(Backlinks.index(pages).count == 1000) }
        print("MESSUNG Rückverweise \(time)")
    }
}
