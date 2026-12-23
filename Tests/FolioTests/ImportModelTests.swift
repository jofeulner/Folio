import Foundation
import FolioCore
import Testing
@testable import Folio

@MainActor
final class ImportModelTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private var workspace: URL { folder.appending(path: "Workspace") }
    private var source: URL { folder.appending(path: "Quelle") }

    init() throws {
        for url in [workspace, source] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        try Data("Siehe [[Zwei]]\n\n![](bild.png)".utf8).write(to: source.appending(path: "Eins.md"))
        try Data("Text".utf8).write(to: source.appending(path: "Zwei.md"))
        try Data([1, 2, 3]).write(to: source.appending(path: "bild.png"))
        try Data("x".utf8).write(to: source.appending(path: "akte.pdf"))
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func openModel() async -> WorkspaceModel {
        let model = WorkspaceModel(saveDelay: .seconds(600))
        await model.open(store: FileWorkspaceStore(root: workspace, backupRoot: folder.appending(path: "Backups")), name: "Test")
        return model
    }

    private var pageFiles: Int { (try? FileManager.default.contentsOfDirectory(atPath: workspace.appending(path: "Pages").path).count) ?? 0 }

    @Test func previewWritesNothingAndImportAddsOneBranch() async throws {
        let model = await openModel()
        await model.createPage()
        let existing = try #require(model.selectedPageID)
        model.prepareImport([source], temporaryRoot: folder)
        await model.importTask?.value
        guard case .preview(_, let plan) = model.importPhase else { Issue.record("Vorschau fehlt"); return }
        #expect(plan.pages.count == 2 && pageFiles == 1)

        model.startImport()
        await model.importTask?.value
        #expect(model.importPhase == nil && model.errorMessage == nil && pageFiles == 4)
        let root = try #require(model.selectedPageID)
        #expect(model.page(root)?.blocks.contains { $0.text.contains("akte.pdf") } == true)
        #expect(model.page(existing)?.parentID == nil && model.tree.roots.map(\.id) == [existing, root])

        let again = await openModel()
        let one = try #require(again.drafts.first { $0.title == "Eins" }), two = try #require(again.drafts.first { $0.title == "Zwei" })
        #expect(one.parentID == root && again.linkSources[two.id] == [one.id])
        let asset = try #require(one.blocks.compactMap(\.asset).first)
        #expect(try await again.imageData(asset) == Data([1, 2, 3]))
    }

    @Test func cancelInPreviewLeavesNoTrace() async throws {
        let model = await openModel()
        model.prepareImport([source], temporaryRoot: folder)
        await model.importTask?.value
        model.cancelImport()
        #expect(model.importPhase == nil && pageFiles == 0)
    }

    @Test func cancelWhileWritingKeepsReport() async throws {
        let model = await openModel()
        model.prepareImport([source], temporaryRoot: folder)
        await model.importTask?.value
        model.startImport()
        model.cancelImport()
        await model.importTask?.value
        let root = try #require(model.selectedPageID)
        #expect(model.importPhase == nil && model.page(root)?.blocks.contains { $0.text.contains("abgebrochen") } == true)
    }

    @Test func missingImageStopsWithMessageAndKeepsRest() async throws {
        let model = await openModel()
        model.prepareImport([source], temporaryRoot: folder)
        await model.importTask?.value
        try FileManager.default.removeItem(at: source.appending(path: "bild.png"))
        model.startImport()
        await model.importTask?.value
        let root = try #require(model.selectedPageID)
        #expect(model.errorMessage != nil && model.page(root)?.blocks.contains { $0.text.contains("gescheitert") } == true)
    }

    @Test func measuresWritingThousandPages() async throws {
        for number in 0..<1000 { try Data("Text \(number)".utf8).write(to: source.appending(path: "S\(number).md")) }
        let model = await openModel()
        model.prepareImport([source], temporaryRoot: folder)
        await model.importTask?.value
        let start = ContinuousClock.now
        model.startImport()
        await model.importTask?.value
        print("MESSUNG Import schreiben \(ContinuousClock.now - start)")
        #expect(model.drafts.count == 1003)
    }

    @Test func keepsWorkspaceDuringImport() async throws {
        let model = await openModel()
        model.prepareImport([source], temporaryRoot: folder)
        await model.importTask?.value
        let other = folder.appending(path: "Anderer")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        await model.open(store: FileWorkspaceStore(root: other, backupRoot: folder.appending(path: "Backups")), name: "Anderer")
        #expect(model.workspaceName == "Test" && model.errorMessage != nil)
        model.cancelImport()
    }

    @Test func csvFileIsImportedAndExported() async throws {
        let model = await openModel()
        let file = source.appending(path: "Ausgaben.csv")
        try Data("Name;Betrag;Bezahlt\nMiete;1250,5;Yes\nStrom;80;No".utf8).write(to: file)
        model.prepareImport([file], temporaryRoot: folder)
        await model.importTask?.value
        model.startImport()
        await model.importTask?.value
        #expect(model.importPhase == nil && model.errorMessage == nil)
        let database = try #require(model.drafts.first { $0.title == "Ausgaben" && $0.database != nil })
        #expect(model.rows(of: database.id).map(\.title) == ["Miete", "Strom"])

        let paid = try #require(database.database?.properties.last)
        model.changeView(database.id) { $0.filters = [ViewFilter(propertyID: paid.id, condition: .isChecked)] }
        // A cell that is still being edited belongs to the export.
        model.beginEdit(try #require(model.rows(of: database.id).first).id, property: nil)
        model.cellEdit?.text = "Miete Januar"
        let target = folder.appending(path: "Export.csv")
        try Panels.writeCSV(database.id, to: target, from: model, locale: Locale(identifier: "de_DE"))
        let data = try Data(contentsOf: target)
        // Without the byte order mark Excel shows broken umlauts.
        #expect(data.starts(with: [0xEF, 0xBB, 0xBF]))
        #expect(String(decoding: data.dropFirst(3), as: UTF8.self) == "Name;Betrag;Bezahlt\r\nMiete Januar;\"1250,5\";Yes\r\n")
    }
}
