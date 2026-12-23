import FolioCore
import Foundation
import Testing
@testable import Folio

@MainActor
final class PageFindTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private let model = WorkspaceModel(saveDelay: .seconds(600))

    init() throws { try FileManager.default.createDirectory(at: folder.appending(path: "Workspace"), withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func page(_ blocks: [Block]) async throws -> UUID {
        await model.open(store: FileWorkspaceStore(root: folder.appending(path: "Workspace"), backupRoot: folder.appending(path: "Backups")), name: "Test")
        await model.createPage()
        let id = try #require(model.selectedPageID)
        model.mutate(id) { $0.blocks = blocks }
        return id
    }

    @Test func movesThroughMatchesInACircle() async throws {
        let blocks = [Block(text: "eins und eins"), Block(text: "eins")]
        _ = try await page(blocks)
        model.showFind()
        model.find("EINS")
        #expect(model.pageFind?.matches.count == 3 && model.pageFind?.selection == 0)
        model.moveFind(by: -1)
        #expect(model.pageFind?.current == TextMatch(fieldID: blocks[1].id, range: 0..<4))
        #expect(model.pageFind?.reveal?.match == model.pageFind?.current)
        model.moveFind(by: 1)
        model.moveFind(by: 1)
        #expect(model.pageFind?.current == TextMatch(fieldID: blocks[0].id, range: 9..<13))
        let highlight = try #require(model.pageFind?.highlight(in: blocks[0].id))
        #expect(highlight.ranges == [0..<4, 9..<13] && highlight.current == 9..<13)
        model.find("zwei")
        model.moveFind(by: 1)
        #expect(model.pageFind?.matches.isEmpty == true && model.pageFind?.current == nil)
    }

    @Test func closingPutsTheCaretAtTheMatch() async throws {
        let block = Block(text: "Der Gipfel")
        let id = try await page([block])
        model.showFind()
        model.find("gipfel")
        model.closeFind()
        #expect(model.pageFind == nil)
        #expect(model.focusRequest?.pageID == id && model.focusRequest?.field == .block(block.id) && model.focusRequest?.utf16Offset == 10)
    }

    @Test func opensCollapsedTogglesOnlyWhenNeeded() async throws {
        var toggle = Block(kind: .toggle, text: "Auf")
        toggle.isCollapsed = true
        let id = try await page([toggle, Block(text: "Gipfel innen", indent: 1), Block(text: "Gipfel außen")])
        model.showFind()
        // While typing, a visible match comes first.
        model.find("Gipfel")
        #expect(model.pageFind?.selection == 1 && model.page(id)?.blocks[0].isCollapsed == true)
        model.moveFind(by: 1)
        #expect(model.pageFind?.selection == 0 && model.page(id)?.blocks[0].isCollapsed == false)
    }

    @Test func keepsUpWithEditsAndClosesWithThePage() async throws {
        let id = try await page([Block(text: "eins"), Block(text: "eins")])
        model.showFind()
        model.find("eins")
        model.moveFind(by: 1)
        model.mutate(id) { $0.blocks.removeLast() }
        model.refreshFind()
        #expect(model.pageFind?.matches.count == 1 && model.pageFind?.selection == 0)
        let serial = model.pageFind?.focusSerial
        model.showFind()
        #expect(model.pageFind?.query == "eins" && model.pageFind?.focusSerial != serial)
        await model.createPage()
        #expect(model.pageFind == nil)
    }

    @Test func databasesHaveNoTextSearch() async throws {
        _ = try await page([])
        #expect(model.canFindOnPage)
        await model.createDatabase()
        #expect(!model.canFindOnPage)
        model.showFind()
        #expect(model.pageFind == nil)
    }
}
