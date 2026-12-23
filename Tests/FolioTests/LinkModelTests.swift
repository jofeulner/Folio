import Foundation
import FolioCore
import Testing
@testable import Folio

@MainActor
final class LinkModelTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private var workspace: URL { folder.appending(path: "Workspace") }

    init() throws { try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func store() -> FileWorkspaceStore { FileWorkspaceStore(root: workspace, backupRoot: folder.appending(path: "Backups")) }

    private func openModel() async -> WorkspaceModel {
        let model = WorkspaceModel(saveDelay: .seconds(600))
        await model.open(store: store(), name: "Test")
        return model
    }

    private func newPage(_ model: WorkspaceModel, _ title: String) async throws -> UUID {
        await model.createPage()
        let id = try #require(model.selectedPageID)
        model.updateTitle(title, of: id)
        return id
    }

    /// Types character by character at the end of the first block.
    private func type(_ text: String, _ model: WorkspaceModel, _ id: UUID) throws {
        for character in text {
            let block = try #require(model.page(id)?.blocks.first)
            let content = block.content + RichText(String(character))
            model.updateContent(content, block: block.id, of: id, caret: TextCaret(utf16Offset: content.length, rect: .zero))
        }
    }

    private func link(_ model: WorkspaceModel, from source: UUID, to query: String) async throws {
        try type("@" + query, model, source)
        let option = try #require(model.mentionMenu?.options.first)
        await model.chooseMention(option, of: source)
    }

    @Test func mentionSurvivesRestartAndRename() async throws {
        let model = await openModel()
        let target = try await newPage(model, "Umzug"), source = try await newPage(model, "Plan")
        try type("Siehe ", model, source)
        try await link(model, from: source, to: "umz")
        #expect(model.page(source)?.blocks[0].text == "Siehe Umzug ")
        #expect(model.backlinks(of: target).map(\.id) == [source])
        #expect(await model.flushAll().isEmpty)
        let file = workspace.appending(path: "Pages/\(source.uuidString.lowercased()).json")
        let files = try FileManager.default.contentsOfDirectory(at: workspace.appending(path: "Pages"), includingPropertiesForKeys: nil)
        let sourceFile = try #require(files.first { $0.lastPathComponent.lowercased() == file.lastPathComponent })
        let before = try Data(contentsOf: sourceFile)

        model.select(target)
        model.updateTitle("Umzug 2027", of: target)
        model.setIcon("📦", of: target)
        #expect(model.backlinks(of: target).first?.snippet == "Siehe 📦 Umzug 2027 ")
        model.select(source)
        #expect(model.page(source)?.blocks[0].text == "Siehe 📦 Umzug 2027 ")
        #expect(await model.flushAll().isEmpty)
        #expect(try Data(contentsOf: sourceFile) == before, "Umbenennen darf keine fremde Datei schreiben")

        let again = await openModel()
        again.select(source)
        #expect(again.page(source)?.blocks[0].text == "Siehe 📦 Umzug 2027 ")
        #expect(again.linkSources[target] == [source])
    }

    @Test func undoRemovesMentionAndBacklink() async throws {
        let model = await openModel()
        let target = try await newPage(model, "Ziel"), source = try await newPage(model, "Quelle")
        try await link(model, from: source, to: "Zie")
        model.undo()
        #expect(model.page(source)?.blocks[0].text == "@Zie" && model.linkSources[target] == nil)
        model.redo()
        #expect(model.linkSources[target] == [source])
    }

    @Test func mentionCanCreatePage() async throws {
        let model = await openModel()
        let source = try await newPage(model, "Quelle")
        try type("[[Ganz neu", model, source)
        #expect(model.mentionMenu?.options == [.create("Ganz neu")])
        await model.chooseMention(.create("Ganz neu"), of: source)
        let target = try #require(model.linkSources.keys.first)
        #expect(model.page(target)?.title == "Ganz neu" && model.page(target)?.parentID == source)
        #expect(model.selectedPageID == source && model.page(source)?.blocks[0].text == "Ganz neu ")
    }

    @Test func menuIgnoresMailAddressesAndCloses() async throws {
        let model = await openModel()
        _ = try await newPage(model, "example")
        let source = try await newPage(model, "Quelle")
        try type("ich@", model, source)
        #expect(model.mentionMenu == nil)
        try type(" @", model, source)
        #expect(model.mentionMenu != nil)
        try type(" ", model, source)
        #expect(model.mentionMenu == nil)
        try type("@e", model, source)
        let block = try #require(model.page(source)?.blocks.first?.id)
        #expect(model.handle(.cancel, in: .block(block), of: source))
        try type("x", model, source)
        #expect(model.mentionMenu == nil)
    }

    @Test func missingTargetKeepsLink() async throws {
        let model = await openModel()
        let target = try await newPage(model, "Ziel"), source = try await newPage(model, "Quelle")
        try await link(model, from: source, to: "Ziel")
        model.moveToTrash(target)
        await model.deletePermanently(target)
        #expect(model.page(target) == nil)
        model.select(nil)
        model.select(source)
        #expect(model.page(source)?.blocks[0].text == "Ziel " && model.page(source)?.linkTargets == [target])
        model.openLinkedPage(target)
        #expect(model.errorMessage != nil && model.selectedPageID == source)
    }

    @Test func conflictCopyKeepsLinks() async throws {
        let model = await openModel()
        let target = try await newPage(model, "Ziel"), source = try await newPage(model, "Quelle")
        #expect(await model.flushAll().isEmpty)
        let other = store()
        let seen = try #require(try await other.open().pages.first { $0.page.id == source })
        var external = seen.page
        external.title = "Extern"
        _ = try await other.save(external, basedOn: seen.fingerprint)
        try await link(model, from: source, to: "Ziel")
        #expect(await model.flushAll().isEmpty)
        let copy = try #require(model.selectedPageID)
        #expect(copy != source && model.linkSources[target] == [copy])
    }
}
