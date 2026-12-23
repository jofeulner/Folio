import FolioCore
import Foundation
import Testing
@testable import Folio

@MainActor
final class PageDuplicateModelTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private var workspace: URL { folder.appending(path: "Workspace") }
    private let model = WorkspaceModel(saveDelay: .seconds(600))

    init() throws { try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func store() -> FileWorkspaceStore { FileWorkspaceStore(root: workspace, backupRoot: folder.appending(path: "Backups")) }

    private func page(_ title: String, below parent: UUID? = nil) async throws -> UUID {
        await model.createPage(parentID: parent)
        let id = try #require(model.selectedPageID)
        model.updateTitle(title, of: id)
        return id
    }

    @Test func copyFollowsTheOriginalAndIsSaved() async throws {
        await model.open(store: store(), name: "Test")
        let first = try await page("Eins")
        _ = try await page("Kind", below: first)
        _ = try await page("Zwei")
        model.select(first)
        // Not saved yet: the copy takes what is on screen.
        model.mutate(first) { $0.blocks = [Block(text: "neuer Text")] }
        await model.duplicatePage(first)
        #expect(model.tree.roots.map(\.title) == ["Eins", "Eins (Kopie)", "Zwei"])
        #expect(model.tree.roots[1].children.map(\.title) == ["Kind"])
        let copy = model.tree.roots[1].id
        #expect(model.selectedPageID == copy && model.page(copy)?.blocks.map(\.text) == ["neuer Text"])
        #expect(model.errorMessage == nil && !model.isBusy)
        #expect(await model.flushAll().isEmpty)
        let snapshot = try await store().open()
        #expect(snapshot.problems.isEmpty && snapshot.pages.count == 5)
    }

    @Test func pagesWithTheSamePositionKeepTheirOrder() async throws {
        await model.open(store: store(), name: "Test")
        var ids: [UUID] = []
        for title in ["A", "B", "C"] { ids.append(try await page(title)) }
        for id in ids { model.mutate(id) { $0.position = 0 } }
        await model.duplicatePage(ids[0])
        #expect(model.tree.roots.map(\.title) == ["A", "A (Kopie)", "B", "C"])
    }

    @Test func duplicatesDatabaseEntryWithoutLeavingTheDatabase() async throws {
        await model.open(store: store(), name: "Test")
        await model.createDatabase()
        let database = try #require(model.selectedPageID)
        let property = try #require(model.page(database)?.database?.properties.first)
        await model.createEntry(in: database)
        let entry = try #require(model.entries(of: database).first?.id)
        model.updateTitle("Eintrag", of: entry)
        model.select(database)
        await model.duplicatePage(entry)
        #expect(model.entries(of: database).map(\.title).sorted() == ["Eintrag", "Eintrag (Kopie)"])
        #expect(model.selectedPageID == database)
        await model.duplicatePage(database)
        let copy = try #require(model.selectedPageID)
        #expect(copy != database && model.entries(of: copy).count == 2 && model.entries(of: database).count == 2)
        #expect(model.page(copy)?.database?.properties.first?.id == property.id)
    }

    @Test func pagesInTheTrashAreNotDuplicated() async throws {
        await model.open(store: store(), name: "Test")
        let id = try await page("Weg")
        model.moveToTrash(id)
        await model.duplicatePage(id)
        #expect(model.pagesInMemory.filter { $0.title.contains("Kopie") }.isEmpty)
    }
}
