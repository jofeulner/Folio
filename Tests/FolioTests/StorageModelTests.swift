import AppKit
import FolioCore
import Foundation
import Testing
@testable import Folio

@MainActor
final class StorageModelTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private var workspace: URL { folder.appending(path: "Workspace") }

    init() throws { try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    /// Die Uhr geht 30 Tage vor, damit neue Dateien als alt gelten. Der Papierkorb ist ein Testordner.
    private func openModel() async -> WorkspaceModel {
        let trash = folder.appending(path: "Trash")
        let files = LocalFileAccess(moveToTrash: {
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: $0, to: trash.appending(path: $0.lastPathComponent))
        })
        let model = WorkspaceModel(saveDelay: .seconds(600))
        await model.open(store: FileWorkspaceStore(
            root: workspace, backupRoot: folder.appending(path: "Backups"), files: files,
            now: { Date().addingTimeInterval(30 * 86_400) }
        ), name: "Test")
        return model
    }

    private func assets() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: workspace.appending(path: "Assets").path)) ?? []
    }

    private func overview(_ model: WorkspaceModel) throws -> StorageOverview {
        guard case .ready(let overview) = model.storagePhase else { throw WorkspaceError.notOpened }
        return overview
    }

    @Test func unsavedAndUndoableFilesStayUntilReopened() async throws {
        let model = await openModel()
        await model.createPage()
        let id = try #require(model.selectedPageID)
        let anchor = try #require(model.page(id)?.blocks.first?.id)
        await model.insertImage(Data("bild".utf8), fileExtension: "png", after: anchor, of: id)
        await model.measureStorage()
        #expect(try overview(model).unusedAssets == [])

        // Gelöscht und gesichert, aber ⌘Z holt das Bild noch zurück.
        let image = try #require(model.page(id)?.blocks.first { $0.kind == .image }?.id)
        model.removeBlock(image, of: id)
        #expect(await model.flushAll().isEmpty)
        await model.measureStorage()
        #expect(try overview(model).unusedAssets == [])

        let again = await openModel()
        await again.measureStorage()
        #expect(try overview(again).unusedAssets?.count == 1)
        await again.trashUnusedAssets()
        #expect(try overview(again).unusedAssets == [] && assets().isEmpty)
        #expect(again.errorMessage == nil)
    }

    @Test func unreadablePageStillShowsBackups() async throws {
        let model = await openModel()
        try Data("{".utf8).write(to: workspace.appending(path: "Pages/\(UUID().uuidString).json"))
        await model.measureStorage()
        #expect(try overview(model).unusedAssets == nil)
        #expect(model.errorMessage == nil)
    }

    @Test func thinningBackupsUpdatesOverview() async throws {
        let model = await openModel()
        let directory = folder.appending(path: "Backups/\(try #require(model.workspaceID).uuidString)/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in ["20200101-080000000-aaaaaaaa.json", "20200101-090000000-bbbbbbbb.json"] {
            try Data("1".utf8).write(to: directory.appending(path: name))
        }
        await model.measureStorage()
        #expect(try overview(model).backups.removable.count == 1)
        await model.thinBackups()
        #expect(try overview(model).backups.total.count == 1 && overview(model).backups.removable.isEmpty)
        model.closeStorage()
        #expect(model.storagePhase == nil)
    }
}
