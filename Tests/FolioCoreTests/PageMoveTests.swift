import Foundation
import Testing
@testable import FolioCore

struct PageMoveTests {
    private let a = Page(title: "A", position: 1), b = Page(title: "B", position: 2), c = Page(title: "C", position: 3)

    @Test func changesOnlyTheMovedPageWhenThereIsRoom() {
        #expect(PageTree.move(c.id, .before(b.id), in: [a, b, c]) == .init(parentID: nil, positions: [c.id: 1.5]))
        #expect(PageTree.move(a.id, .lastChild(of: nil), in: [a, b, c])?.positions == [a.id: 4])
        #expect(PageTree.move(c.id, .lastChild(of: a.id), in: [a, b, c]) == .init(parentID: a.id, positions: [c.id: 0]))
    }

    @Test func renumbersWhenPositionsCollide() {
        let pages = ["A", "B", "C"].map { Page(title: $0) }
        #expect(PageTree.move(pages[2].id, .before(pages[1].id), in: pages)?.positions
            == [pages[0].id: 1, pages[2].id: 2, pages[1].id: 3])
    }

    @Test func refusesCyclesAndUnknownTargets() {
        let child = Page(parentID: a.id, title: "Kind")
        #expect(PageTree.move(a.id, .lastChild(of: child.id), in: [a, child]) == nil)
        #expect(PageTree.move(a.id, .after(child.id), in: [a, child]) == nil)
        #expect(PageTree.move(a.id, .before(a.id), in: [a]) == nil)
        #expect(PageTree.move(a.id, .before(UUID()), in: [a]) == nil)
    }
}
