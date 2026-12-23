import FolioCore
import Foundation
import Testing
@testable import Folio

@MainActor
final class TemplateModelTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private let model = WorkspaceModel(saveDelay: .seconds(600))

    init() throws { try FileManager.default.createDirectory(at: folder.appending(path: "Workspace"), withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func open() async {
        await model.open(store: FileWorkspaceStore(root: folder.appending(path: "Workspace"), backupRoot: folder.appending(path: "Backups")), name: "Test")
    }

    @Test func newPageFromTemplateIsAnIndependentCopy() async throws {
        await open()
        await model.createPage()
        let id = try #require(model.selectedPageID)
        model.updateTitle("Protokoll", of: id)
        model.mutate(id) { $0.blocks = [Block(kind: .heading2, text: "Teilnehmende")] }
        await model.createPage(parentID: id)
        model.setTemplate(true, id)
        #expect(model.tree.roots.isEmpty && model.tree.templates.map(\.title) == ["Protokoll"])
        await model.createPage(fromTemplate: id)
        let new = try #require(model.selectedPageID)
        #expect(new != id && model.page(new)?.isTemplate == false && model.page(new)?.blocks.map(\.text) == ["Teilnehmende"])
        #expect(model.tree.roots.map(\.title) == ["Protokoll"] && model.tree.roots[0].children.count == 1)
        #expect(model.focusRequest?.field == .title && model.focusRequest?.pageID == new)
        model.updateTitle("Montag", of: new)
        #expect(model.page(id)?.title == "Protokoll")
        #expect(await model.flushAll().isEmpty)
        model.setTemplate(false, id)
        #expect(model.tree.roots.count == 2 && model.tree.templates.isEmpty)
        // Without the mark it is no longer a pattern.
        await model.createPage(fromTemplate: id)
        #expect(model.tree.roots.count == 2)
    }

    @Test func databaseTemplatesFillNewEntries() async throws {
        await open()
        await model.createDatabase()
        let database = try #require(model.selectedPageID)
        let status = try #require(model.page(database)?.database?.properties.first)
        let options = try #require(status.options)
        await model.createTemplate(in: database)
        let template = try #require(model.selectedPageID)
        #expect(template != database)
        model.updateTitle("Fehlerbericht", of: template)
        model.setValue(.select(options[1].id), of: status.id, in: template)
        #expect(model.entries(of: database).isEmpty && model.templates(of: database).map(\.id) == [template])
        #expect(model.tree.templates.isEmpty)
        model.select(database)
        await model.createPage(fromTemplate: template)
        let entry = try #require(model.entries(of: database).first)
        #expect(entry.title == "Fehlerbericht" && entry.values[status.id] == .select(options[1].id) && model.selectedPageID == entry.id)
        #expect(model.entries(of: database).count == 1 && model.templates(of: database).count == 1)
        // Changing the type also converts the values in templates.
        model.convertProperty(status.id, to: .text, in: database)
        #expect(model.page(template)?.values[status.id] == model.page(entry.id)?.values[status.id])
        #expect(model.page(template)?.values[status.id]?.kind == .text)
    }

    @Test func templatesAreNotOfferedAsLinksAndMovingSkipsThem() async throws {
        await open()
        var ids: [UUID] = []
        for title in ["Eins", "Vorlage", "Zwei"] {
            await model.createPage()
            ids.append(try #require(model.selectedPageID))
            model.updateTitle(title, of: ids[ids.count - 1])
        }
        model.setTemplate(true, ids[1])
        model.movePage(ids[2], by: -1)
        #expect(model.tree.roots.map(\.title) == ["Zwei", "Eins"])
        let block = try #require(model.page(ids[0])?.blocks.first?.id)
        model.updateContent(RichText("@"), block: block, of: ids[0], isComposing: false, caret: TextCaret(utf16Offset: 1, rect: .zero))
        let options = try #require(model.mentionMenu?.options)
        #expect(options.contains(.page(ids[2])) && !options.contains(.page(ids[1])))
        #expect(model.search("Vorlage").map(\.pageID) == [ids[1]])
    }

    @Test func undoKeepsTheTemplateMark() async throws {
        await open()
        await model.createPage()
        let id = try #require(model.selectedPageID)
        model.mutate(id) { $0.blocks = [Block(text: "Neu")] }
        model.setTemplate(true, id)
        model.undo()
        #expect(model.page(id)?.isTemplate == true && model.page(id)?.blocks.first?.text == "")
        model.setTemplate(false, id)
        model.redo()
        #expect(model.page(id)?.isTemplate == false && model.page(id)?.blocks.first?.text == "Neu")
    }
}
