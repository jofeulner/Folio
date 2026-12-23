import AppKit
import FolioCore
import Foundation
import Testing
@testable import Folio

/// Holds saves until the test releases them, or makes them fail.
private actor GatedStore: WorkspaceStore {
    private let base: FileWorkspaceStore
    private var gated: Operation?
    private var failing = false
    private(set) var loads = 0
    private var gate: CheckedContinuation<Void, Never>?
    private var arrival: CheckedContinuation<Void, Never>?

    init(_ base: FileWorkspaceStore) { self.base = base }

    struct Failure: Error {}
    enum Operation { case save, load, create }

    func setFailing(_ value: Bool) { failing = value }
    func holdNext(_ operation: Operation) { gated = operation }
    func waitUntilHeld() async {
        if gate == nil { await withCheckedContinuation { arrival = $0 } }
    }
    private func pause(_ operation: Operation) async {
        guard gated == operation else { return }
        gated = nil
        await withCheckedContinuation {
            gate = $0
            arrival?.resume()
            arrival = nil
        }
    }
    func release() { gate?.resume(); gate = nil }

    func open() async throws -> WorkspaceSnapshot { try await base.open() }
    func load() async throws -> WorkspaceSnapshot {
        loads += 1
        let snapshot = try await base.load()
        await pause(.load)
        return snapshot
    }
    func create(_ page: Page) async throws -> LoadedPage {
        if failing { throw Failure() }
        let loaded = try await base.create(page)
        await pause(.create)
        return loaded
    }
    func save(_ page: Page, basedOn fingerprint: Fingerprint) async throws -> SaveOutcome {
        if failing { throw Failure() }
        await pause(.save)
        return try await base.save(page, basedOn: fingerprint)
    }
    func writeRescueCopy(of page: Page) async throws -> URL { try await base.writeRescueCopy(of: page) }
    func requestDownload(fileName: String) async throws { try await base.requestDownload(fileName: fileName) }
    func delete(_ id: UUID, basedOn fingerprint: Fingerprint) async throws {
        if failing { throw Failure() }
        try await base.delete(id, basedOn: fingerprint)
    }
    func addAsset(_ data: Data, fileExtension: String) async throws -> String {
        try await base.addAsset(data, fileExtension: fileExtension)
    }
    func addAsset(copying source: URL) async throws -> String { try await base.addAsset(copying: source) }
    func copyAsset(_ name: String, to destination: URL) async throws { try await base.copyAsset(name, to: destination) }
    func assetData(_ name: String) async throws -> Data { try await base.assetData(name) }
    func versions(of id: UUID) async throws -> [PageVersion] { try await base.versions(of: id) }
    func page(at version: PageVersion, of id: UUID) async throws -> Page { try await base.page(at: version, of: id) }
    func backupReport() async throws -> BackupReport { try await base.backupReport() }
    func removeBackups(_ files: [StoredFile]) async throws -> Int { try await base.removeBackups(files) }
    func unusedAssets(alsoUsed: Set<String>) async throws -> [StoredFile] { try await base.unusedAssets(alsoUsed: alsoUsed) }
    func trashAssets(_ files: [StoredFile], alsoUsed: Set<String>) async throws -> Int {
        try await base.trashAssets(files, alsoUsed: alsoUsed)
    }
}

extension WorkspaceModel {
    fileprivate func updateText(_ text: String, block blockID: UUID, of id: UUID) {
        updateContent(RichText(text), block: blockID, of: id)
    }
}

@MainActor
final class WorkspaceModelTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private var workspace: URL { folder.appending(path: "Workspace") }

    init() throws { try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func fileStore() -> FileWorkspaceStore {
        FileWorkspaceStore(root: workspace, backupRoot: folder.appending(path: "Backups"))
    }

    /// Long delay: without explicit saving the test writes nothing.
    private func openModel(_ store: (any WorkspaceStore)? = nil, delay: Duration = .seconds(600)) async -> WorkspaceModel {
        let model = WorkspaceModel(saveDelay: delay)
        await model.open(store: store ?? fileStore(), name: "Test")
        #expect(model.phase == .ready)
        return model
    }

    private func newPage(_ model: WorkspaceModel, title: String = "", parent: UUID? = nil) async throws -> UUID {
        await model.createPage(parentID: parent)
        let id = try #require(model.selectedPageID)
        if !title.isEmpty { model.updateTitle(title, of: id) }
        return id
    }

    private func firstBlock(_ model: WorkspaceModel, _ id: UUID) throws -> Block {
        try #require(model.page(id)?.blocks.first)
    }

    private func diskPages() async throws -> [Page] { try await fileStore().open().pages.map(\.page) }

    @Test func noteSurvivesRestart() async throws {
        let model = await openModel()
        let parent = try await newPage(model, title: "Reise")
        #expect(model.focusRequest?.field == .title)
        let child = try await newPage(model, title: "Gepäck", parent: parent)
        let block = try firstBlock(model, child)
        model.updateText("Hüte\nund Schuhe", block: block.id, of: child)
        model.setKind(.task, block: block.id, of: child)
        model.toggleTask(block.id, of: child)
        #expect(await model.flushAll().isEmpty)

        let again = await openModel()
        #expect(again.page(parent)?.title == "Reise")
        #expect(again.page(child)?.parentID == parent)
        #expect(again.page(child)?.blocks == [Block(id: block.id, kind: .task, text: "Hüte\nund Schuhe", checked: true)])
        #expect(again.tree.roots.first?.children.map(\.title) == ["Gepäck"])
    }

    @Test func savesAfterQuietPeriod() async throws {
        let model = await openModel(delay: .milliseconds(20))
        let id = try await newPage(model, title: "Automatisch")
        for _ in 0..<200 where model.status(of: id) != .saved { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.status(of: id) == .saved)
        #expect(try await diskPages().map(\.title) == ["Automatisch"])
    }

    @Test func olderSaveDoesNotMarkNewerDraftAsSaved() async throws {
        let store = GatedStore(fileStore())
        let model = await openModel(store)
        let id = try await newPage(model)
        await store.holdNext(.save)
        model.updateTitle("Eins", of: id)
        let saving = Task { await model.saveOnce(id) }
        await store.waitUntilHeld()
        model.updateTitle("Eins Zwei", of: id)
        await store.release()
        _ = await saving.value
        #expect(model.page(id)?.title == "Eins Zwei")
        #expect(model.status(of: id) == .saving)
        #expect(try await diskPages().map(\.title) == ["Eins"])

        #expect(await model.flush(id))
        #expect(model.status(of: id) == .saved)
        #expect(try await diskPages().map(\.title) == ["Eins Zwei"])
    }

    @Test func fastTypingAndSwitchingPagesLosesNothing() async throws {
        let model = await openModel(delay: .milliseconds(1))
        let first = try await newPage(model, title: "A")
        let second = try await newPage(model, title: "B")
        let blocks = [first: try firstBlock(model, first).id, second: try firstBlock(model, second).id]
        var expected = [first: "", second: ""]
        for index in 0..<120 {
            let id = index.isMultiple(of: 7) ? first : second
            model.select(id)
            expected[id]! += "ä\(index) "
            model.updateText(expected[id]!, block: blocks[id]!, of: id)
            if index.isMultiple(of: 5) { try await Task.sleep(for: .milliseconds(2)) }
        }
        #expect(await model.flushAll().isEmpty)
        let disk = Dictionary(uniqueKeysWithValues: try await diskPages().map { ($0.id, $0.blocks[0].text) })
        #expect(disk == expected)
    }

    @Test func switchingPagesSavesPendingDraft() async throws {
        let model = await openModel()
        let first = try await newPage(model)
        let second = try await newPage(model)
        model.select(first)
        model.updateTitle("Gesichert", of: first)
        model.select(second)
        for _ in 0..<200 where model.status(of: first) != .saved { try await Task.sleep(for: .milliseconds(10)) }
        #expect(try await diskPages().contains { $0.title == "Gesichert" })
    }

    @Test func failureStaysVisibleAndKeepsDraft() async throws {
        let store = GatedStore(fileStore())
        let model = await openModel(store)
        let id = try await newPage(model)
        await store.setFailing(true)
        model.updateTitle("Entwurf", of: id)
        #expect(await model.flushAll() == [id])
        guard case .failed = model.status(of: id) else { Issue.record("Fehlerstatus erwartet"); return }
        #expect(model.page(id)?.title == "Entwurf")
        model.updateTitle("Entwurf 2", of: id)
        guard case .failed = model.status(of: id) else { Issue.record("Fehler muss sichtbar bleiben"); return }

        let rescue = try #require(await model.writeRescueCopy(of: id))
        #expect(try PageCodec.decode(Data(contentsOf: rescue)).title == "Entwurf 2")
        await store.setFailing(false)
        #expect(await model.flushAll().isEmpty)
        #expect(model.status(of: id) == .saved)
    }

    @Test func conflictMovesTypingIntoCopy() async throws {
        let store = GatedStore(fileStore())
        let model = await openModel(store)
        let id = try await newPage(model, title: "Plan")
        #expect(await model.flush(id))
        let block = try firstBlock(model, id)

        let other = fileStore()
        let seen = try #require(try await other.open().pages.first)
        var external = seen.page
        external.blocks[0].text = "vom anderen Mac"
        _ = try await other.save(external, basedOn: seen.fingerprint)

        await store.holdNext(.save)
        model.updateText("lokal", block: block.id, of: id)
        let saving = Task { await model.saveOnce(id) }
        await store.waitUntilHeld()
        model.updateText("lokal weiter", block: block.id, of: id)
        await store.release()
        _ = await saving.value

        let copy = try #require(model.selectedPageID)
        #expect(copy != id)
        #expect(model.page(copy)?.title == "Plan (Konfliktkopie)")
        #expect(model.page(id)?.blocks[0].text == "vom anderen Mac")
        // A key press that still carries the old page ID belongs into the copy as well.
        model.updateText("lokal weiter!", block: block.id, of: id)
        #expect(await model.flushAll().isEmpty)
        #expect(model.status(of: copy) == .conflict)
        #expect(model.conflict(for: copy)?.originalID == id)
        #expect(Set(try await diskPages().map(\.blocks[0].text)) == ["vom anderen Mac", "lokal weiter!"])
    }

    @Test func reloadUpdatesOnlyCleanPages() async throws {
        let model = await openModel()
        let clean = try await newPage(model, title: "Sauber")
        let dirty = try await newPage(model, title: "Entwurf")
        let gone = try await newPage(model, title: "Gelöscht")
        #expect(await model.flushAll().isEmpty)

        let other = fileStore()
        for loaded in try await other.open().pages where loaded.page.id != gone {
            var page = loaded.page
            page.title += " extern"
            _ = try await other.save(page, basedOn: loaded.fingerprint)
        }
        try FileManager.default.removeItem(at: workspace.appending(path: "Pages/\(gone.uuidString).json"))
        model.updateTitle("Entwurf lokal", of: dirty)
        await model.reload()
        #expect(model.page(clean)?.title == "Sauber extern")
        #expect(model.page(dirty)?.title == "Entwurf lokal")
        #expect(model.page(gone) == nil)
        #expect(model.selectedPageID == nil)
    }

    @Test func externalWriteReachesOpenModel() async throws {
        let model = WorkspaceModel(saveDelay: .seconds(600))
        await model.open(folder: workspace, backupRoot: folder.appending(path: "Backups"))
        let id = try await newPage(model, title: "Vorher")
        #expect(await model.flushAll().isEmpty)
        let other = fileStore()
        let loaded = try #require(try await other.open().pages.first)
        var page = loaded.page
        page.title = "Nachher"
        _ = try await other.save(page, basedOn: loaded.fingerprint)
        for _ in 0..<500 where model.page(id)?.title != "Nachher" { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.page(id)?.title == "Nachher")
        // Unregisters the presenter again.
        await model.open(store: fileStore(), name: "Ende")
    }

    @Test func corruptedOriginalSurvivesConflict() async throws {
        let model = await openModel()
        let id = try await newPage(model, title: "Plan")
        #expect(await model.flush(id))
        let url = workspace.appending(path: "Pages/\(id.uuidString).json")
        let broken = Data("{ halb übertragen".utf8)
        try broken.write(to: url)
        model.updateTitle("Plan lokal", of: id)
        #expect(await model.flushAll().isEmpty)
        #expect(try Data(contentsOf: url) == broken)
        let copy = try #require(model.selectedPageID)
        #expect(model.page(copy)?.title == "Plan lokal (Konfliktkopie)")
        await model.reload()
        #expect(model.problems.map(\.fileName) == ["\(id.uuidString).json"])
    }

    @Test func slashMenuTurnsEmptyBlockIntoChosenKind() async throws {
        let model = await openModel()
        let id = try await newPage(model)
        let block = try firstBlock(model, id).id
        model.updateText("/", block: block, of: id)
        #expect(model.slashMenu?.options == SlashOption.all)
        #expect(model.handle(.moveDown(atEdge: false), in: .block(block), of: id))
        #expect(model.handle(.insertNewline(utf16Offset: 1), in: .block(block), of: id))
        #expect(model.slashMenu == nil)
        #expect(try firstBlock(model, id) == Block(id: block, kind: .heading1, text: ""))
        #expect(model.page(id)?.blocks.count == 1)
    }

    @Test func slashMenuFiltersAndEscapeKeepsText() async throws {
        let model = await openModel()
        let id = try await newPage(model)
        let block = try firstBlock(model, id).id
        model.updateText("/", block: block, of: id)
        model.updateText("/über", block: block, of: id)
        #expect(model.slashMenu?.options == [.block(.heading1), .block(.heading2), .block(.heading3)])
        #expect(model.handle(.cancel, in: .block(block), of: id))
        #expect(model.slashMenu == nil)
        #expect(try firstBlock(model, id).text == "/über")

        model.updateText("Text", block: block, of: id)
        model.updateText("Text/", block: block, of: id)
        #expect(model.slashMenu == nil)
    }

    @Test func returnInTitleFocusesFirstBlock() async throws {
        let model = await openModel()
        let id = try await newPage(model)
        #expect(model.handle(.insertNewline(utf16Offset: 0), in: .title, of: id))
        #expect(model.focusRequest?.field == .block(try firstBlock(model, id).id))
    }

    @Test func undoCoversBlockOperations() async throws {
        let model = await openModel()
        let id = try await newPage(model)
        let block = try firstBlock(model, id).id
        model.updateText("EinsZwei", block: block, of: id)
        #expect(model.handle(.insertNewline(utf16Offset: 4), in: .block(block), of: id))
        model.removeBlock(block, of: id)
        #expect(model.page(id)?.blocks.map(\.text) == ["Zwei"])
        model.undo()
        #expect(model.page(id)?.blocks.map(\.text) == ["Eins", "Zwei"])
        model.undo()
        #expect(model.page(id)?.blocks.map(\.text) == ["EinsZwei"])
        model.redo()
        #expect(model.page(id)?.blocks.map(\.text) == ["Eins", "Zwei"])
        #expect(await model.flushAll().isEmpty)
        #expect(try await diskPages().first?.blocks.map(\.text) == ["Eins", "Zwei"])
    }

    @Test func shortcutIsASeparateUndoStep() async throws {
        let model = await openModel()
        let id = try await newPage(model)
        let block = try firstBlock(model, id).id
        model.updateText("-", block: block, of: id)
        model.updateText("- ", block: block, of: id)
        #expect(try firstBlock(model, id).kind == .bulleted)
        model.undo()
        #expect(try firstBlock(model, id).kind == .paragraph)
        #expect(try firstBlock(model, id).text == "- ")
        model.updateText("--", block: block, of: id)
        model.updateText("---", block: block, of: id)
        #expect(model.page(id)?.blocks.map(\.kind) == [.divider, .paragraph])
    }

    @Test func slashPageCreatesLinkedSubpage() async throws {
        let model = await openModel()
        let id = try await newPage(model, title: "Eltern")
        let block = try firstBlock(model, id).id
        model.updateText("/", block: block, of: id)
        await model.createSubpage(in: block, of: id)
        let child = try #require(model.selectedPageID)
        #expect(child != id && model.page(child)?.parentID == id)
        #expect(try firstBlock(model, id).kind == .page && firstBlock(model, id).pageID == child)
        #expect(model.ancestors(of: child).map(\.id) == [id])
    }

    @Test func trashRestoreAndPermanentDeletion() async throws {
        let model = await openModel()
        let parent = try await newPage(model, title: "Eltern")
        let child = try await newPage(model, title: "Kind", parent: parent)
        model.moveToTrash(child)
        model.moveToTrash(parent)
        #expect(model.tree.roots.isEmpty && model.trash.count == 2)
        #expect(await model.flushAll().isEmpty)

        let again = await openModel()
        #expect(again.trash.count == 2)
        again.restore(child)
        #expect(again.page(child)?.parentID == nil && !again.isInTrash(child))
        await again.deletePermanently(child)
        #expect(again.page(child) != nil, "Nur Seiten im Papierkorb lassen sich löschen")
        await again.deletePermanently(parent)
        #expect(again.page(parent) == nil && again.errorMessage == nil)
        #expect(await again.flushAll().isEmpty)
        #expect(try await diskPages().map(\.id) == [child])
    }

    @Test func failedDeletionKeepsPage() async throws {
        let store = GatedStore(fileStore())
        let model = await openModel(store)
        let id = try await newPage(model, title: "Bleibt")
        model.moveToTrash(id)
        #expect(await model.flushAll().isEmpty)
        await store.setFailing(true)
        await model.deletePermanently(id)
        #expect(model.page(id)?.title == "Bleibt" && model.errorMessage != nil)
        #expect(try await diskPages().map(\.id) == [id])
    }

    @Test func movedPagesKeepOrderAfterRestart() async throws {
        let model = await openModel()
        let a = try await newPage(model, title: "A"), b = try await newPage(model, title: "B")
        let c = try await newPage(model, title: "C")
        #expect(model.movePage(c, .before(a)))
        #expect(model.movePage(b, .lastChild(of: a)))
        #expect(!model.movePage(a, .lastChild(of: b)))
        #expect(await model.flushAll().isEmpty)
        let again = await openModel()
        #expect(again.tree.roots.map(\.title) == ["C", "A"])
        #expect(again.tree.roots.last?.children.map(\.title) == ["B"])
    }

    @Test func imagesAreStoredAndExported() async throws {
        let model = await openModel()
        let id = try await newPage(model, title: "Bilder")
        let data = Data("synthetisches Bild".utf8)
        await model.insertImage(data, fileExtension: "PNG", after: try firstBlock(model, id).id, of: id)
        let name = try #require(model.page(id)?.blocks.last?.asset)
        #expect(try await model.imageData(name) == data)
        let target = folder.appending(path: "Export.md")
        try await Panels.writeMarkdown(try #require(model.page(id)), to: target, from: model)
        #expect(try String(contentsOf: target, encoding: .utf8).contains("](<Export-Dateien/\(name)>)"))
        #expect(try Data(contentsOf: folder.appending(path: "Export-Dateien/\(name)")) == data)
    }

    private func source(_ name: String, _ text: String = "Inhalt") throws -> URL {
        let url = folder.appending(path: "Quelle/\(name)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test func filesAreAttachedPreviewedAndSaved() async throws {
        let model = await openModel()
        let id = try await newPage(model, title: "Anhänge")
        let first = try firstBlock(model, id).id
        model.setKind(.file, block: first, of: id)
        let pdf = try source("Vertrag [neu].pdf"), text = try source("ohne Endung"), fake = try source("kaputt.png")
        await model.addFiles([pdf, text], .into(first), of: id)
        await model.addFiles([fake, folder.appending(path: "Quelle")], .after(first), of: id)
        // A folder fails with a message, the rest arrives. An unreadable image remains a file.
        #expect(model.errorMessage?.contains("Quelle") == true && model.filesBeingAdded == 0)
        let blocks = try #require(model.page(id)?.blocks)
        #expect(blocks.map(\.text) == ["Vertrag [neu].pdf", "kaputt.png", "ohne Endung"] && blocks.allSatisfy { $0.kind == .file && $0.fileSize == 6 })
        #expect(blocks[0].id == first)
        #expect(await model.flushAll().isEmpty)
        #expect(try await diskPages().first { $0.id == id }?.blocks == blocks)

        await model.previewFile(blocks[0])
        let preview = try #require(model.previewURL)
        #expect(preview.lastPathComponent == "Vertrag [neu].pdf" && !preview.path.hasPrefix(workspace.path))
        #expect(try String(contentsOf: preview, encoding: .utf8) == "Inhalt" && !FileManager.default.isWritableFile(atPath: preview.path))
        model.removePreviews()
        #expect(!FileManager.default.fileExists(atPath: preview.path))

        let target = try source("Ziel.pdf", "alt")
        await model.saveFile(blocks[0], to: target)
        #expect(try String(contentsOf: target, encoding: .utf8) == "Inhalt")

        let export = folder.appending(path: "Export.md")
        try await Panels.writeMarkdown(try #require(model.page(id)), to: export, from: model)
        let asset = try #require(blocks[0].asset)
        #expect(try String(contentsOf: export, encoding: .utf8).contains("[Vertrag \\[neu\\].pdf](<Export-Dateien/\(asset)>)"))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Export-Dateien/\(asset)").path))

        // If the file is missing, the block stays and a message appears.
        model.errorMessage = nil
        try FileManager.default.removeItem(at: workspace.appending(path: "Assets/\(asset)"))
        model.previewURL = nil
        await model.previewFile(blocks[0])
        #expect(model.errorMessage != nil && model.previewURL == nil && model.page(id)?.blocks == blocks)
    }

    @Test func attachingIsOneUndoStep() async throws {
        let model = await openModel()
        let id = try await newPage(model, title: "A")
        let before = model.page(id)?.blocks
        await model.addFiles([try source("a.txt"), try source("b.txt")], .after(try firstBlock(model, id).id), of: id)
        #expect(model.page(id)?.blocks.suffix(2).map(\.text) == ["a.txt", "b.txt"])
        model.undo()
        #expect(model.page(id)?.blocks == before)
    }

    @Test func fileNamesFromPagesCannotFormPaths() {
        for name in ["../../boese.sh", ".versteckt", "", "a/b:c"] {
            var block = Block(kind: .file, text: name)
            block.asset = "x.pdf"
            let result = WorkspaceModel.fileName(of: block)
            #expect(!result.contains("/") && !result.contains(":") && !result.hasPrefix("."))
        }
    }

    @Test func linksAllowOnlyWebAndMail() {
        #expect(LinkAddress.normalized("example.org/a") == "https://example.org/a")
        #expect(LinkAddress.normalized("mailto:a@example.org") == "mailto:a@example.org")
        for address in ["file:///etc/passwd", "javascript:alert(1)", "x-apple.systempreferences:a", "wort", "zwei worte.de"] {
            #expect(LinkAddress.normalized(address) == nil)
        }
    }

    // MARK: Switching workspaces

    private func otherWorkspace() async throws -> FileWorkspaceStore {
        let url = folder.appending(path: "Anderer")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let store = FileWorkspaceStore(root: url, backupRoot: folder.appending(path: "Backups"))
        _ = try await store.open()
        _ = try await store.create(Page(title: "Neu"))
        return store
    }

    @Test func slowReloadDoesNotReachTheNextWorkspace() async throws {
        let store = GatedStore(fileStore()), other = try await otherWorkspace()
        let model = await openModel(store)
        _ = try await newPage(model, title: "Alt")
        #expect(await model.flushAll().isEmpty)
        await store.holdNext(.load)
        let reload = Task { await model.reload() }
        await store.waitUntilHeld()
        await model.open(store: other, name: "Anderer")
        await store.release()
        await reload.value
        #expect(model.workspaceName == "Anderer" && model.drafts.map(\.title) == ["Neu"])
        #expect(model.workspaceWarning == nil)
    }

    @Test func slowPageCreationDoesNotReachTheNextWorkspace() async throws {
        let store = GatedStore(fileStore()), other = try await otherWorkspace()
        let model = await openModel(store)
        await store.holdNext(.create)
        let creation = Task { await model.createPage() }
        await store.waitUntilHeld()
        await model.open(store: other, name: "Anderer")
        await store.release()
        await creation.value
        #expect(model.drafts.map(\.title) == ["Neu"] && model.selectedPageID == nil)
        #expect(try await diskPages().count == 1)
    }

    @Test func keepsWorkspaceWhileFilesAreCopied() async throws {
        let model = await openModel(), other = try await otherWorkspace()
        model.filesBeingAdded = 1
        await model.open(store: other, name: "Anderer")
        #expect(model.workspaceName == "Test" && model.errorMessage != nil && model.phase == .ready)
        model.filesBeingAdded = 0
        await model.open(store: other, name: "Anderer")
        #expect(model.workspaceName == "Anderer")
    }

    // MARK: Problems of other pages

    @Test func failureOfAnotherPageIsVisible() async throws {
        let store = GatedStore(fileStore())
        let model = await openModel(store)
        let entry = try await newPage(model, title: "Eintrag"), open = try await newPage(model, title: "Offen")
        #expect(await model.flushAll().isEmpty)
        #expect(model.overallStatus(of: open) == .saved)
        await store.setFailing(true)
        model.updateTitle("Eintrag 2", of: entry)
        #expect(await model.flushAll() == [entry])
        #expect(model.status(of: open) == .saved)
        guard case .failed = model.overallStatus(of: open) else { Issue.record("Fehler bleibt verborgen"); return }
        await store.setFailing(false)
        #expect(await model.flushAll().isEmpty)
        #expect(model.overallStatus(of: open) == .saved)
    }

    @Test func conflictOfAnotherPageIsVisible() async throws {
        let model = await openModel()
        let entry = try await newPage(model, title: "Eintrag"), open = try await newPage(model, title: "Offen")
        #expect(await model.flushAll().isEmpty)
        let other = fileStore()
        let loaded = try #require(try await other.open().pages.first { $0.page.id == entry })
        var changed = loaded.page
        changed.title = "Von außen"
        _ = try await other.save(changed, basedOn: loaded.fingerprint)
        model.updateTitle("Von hier", of: entry)
        #expect(await model.flushAll().isEmpty)
        #expect(model.status(of: open) == .saved && model.overallStatus(of: open) == .conflict)
    }

    @Test func exportsTextWhenAFileIsMissing() async throws {
        let model = await openModel()
        let id = try await newPage(model, title: "Bericht")
        model.mutate(id) { page in
            var gone = Block(kind: .file, text: "akte.pdf")
            gone.asset = "weg.pdf"
            page.blocks = [Block(text: "Wichtig"), gone]
        }
        let target = folder.appending(path: "Bericht.md")
        let missing = try await Panels.writeMarkdown(try #require(model.page(id)), to: target, from: model)
        #expect(missing == ["akte.pdf"])
        #expect(try String(contentsOf: target, encoding: .utf8).contains("Wichtig"))
    }

    @Test func conflictCopyAdoptsSubpagesOfADeletedPage() async throws {
        let model = await openModel()
        let parent = try await newPage(model, title: "Projekt"), child = try await newPage(model, title: "Teil", parent: parent)
        #expect(await model.flushAll().isEmpty)
        try FileManager.default.removeItem(at: workspace.appending(path: "Pages/\(parent.uuidString).json"))
        model.updateTitle("Projekt neu", of: parent)
        #expect(await model.flushAll().isEmpty)
        let note = try #require(model.conflict(for: parent))
        await model.reload()
        #expect(model.abandonedSubpages(of: note).map(\.id) == [child])
        model.adoptSubpages(of: note)
        #expect(await model.flushAll().isEmpty)
        #expect(model.abandonedSubpages(of: note).isEmpty && model.tree.orphans.isEmpty)
        #expect(try await diskPages().first { $0.id == child }?.parentID == note.copyID)
    }

    @Test func runningCopyCountsAsWriting() async throws {
        let model = await openModel()
        #expect(!model.isWriting)
        model.filesBeingAdded = 1
        #expect(model.isWriting)
    }

    @Test func emptyLinkAddressSurvivesEditing() {
        let content = RichText("abc", marks: [TextMark(start: 0, length: 3, style: .link, value: "")])
        let renderer = TextRenderer(style: .body)
        #expect(TextRenderer.content(of: renderer.render(content)) == content)
    }

    @Test func pastedTaskWithoutStateStaysReadable() throws {
        let data = Data(#"{"blocks":[{"id":"\#(UUID().uuidString)","kind":"task","text":"a"}],"isInline":false}"#.utf8)
        let previous = BlockClipboard.pasteboard
        defer { BlockClipboard.pasteboard = previous }
        BlockClipboard.pasteboard = NSPasteboard(name: .init("FolioTests-\(UUID().uuidString)"))
        BlockClipboard.pasteboard.clearContents()
        BlockClipboard.pasteboard.setData(data, forType: .init("org.folio.blocks"))
        #expect(BlockClipboard.read()?.blocks.first?.checked == false)
    }

    // MARK: Findings of the second review

    @Test func reloadWaitsForTheImport() async throws {
        let store = GatedStore(fileStore())
        let model = await openModel(store)
        model.importPhase = .writing(done: 0, total: 1)
        await model.reload()
        await model.reload()
        #expect(await store.loads == 0)
        model.importPhase = nil
        for _ in 0..<300 where await store.loads == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await store.loads == 1)
    }

    @Test func cellTypedWhileSwitchingWorkspacesIsSaved() async throws {
        let store = GatedStore(fileStore()), other = try await otherWorkspace()
        let model = await openModel(store)
        let id = try await newPage(model, title: "Alt")
        #expect(await model.flushAll().isEmpty)
        model.toggleFavorite(id)
        await store.holdNext(.save)
        let opening = Task { await model.open(store: other, name: "Anderer") }
        await store.waitUntilHeld()
        model.beginEdit(id, property: nil)
        model.cellEdit?.text = "Getippt"
        await store.release()
        await opening.value
        #expect(model.workspaceName == "Anderer")
        #expect(try await diskPages().map(\.title) == ["Getippt"])
    }

    @Test func hangingReadDoesNotBlockTheNextWorkspace() async throws {
        let store = GatedStore(fileStore()), other = try await otherWorkspace()
        let model = await openModel(store)
        await store.holdNext(.load)
        let old = Task { await model.reload() }
        await store.waitUntilHeld()
        await model.open(store: other, name: "Anderer")
        _ = try await other.create(Page(title: "Dazu"))
        await model.reload()
        #expect(Set(model.drafts.map(\.title)) == ["Neu", "Dazu"])
        await store.release()
        await old.value
        #expect(Set(model.drafts.map(\.title)) == ["Neu", "Dazu"])
    }

    @Test func undoKeepsTheNameOfTheConflictCopy() async throws {
        let model = await openModel()
        let id = try await newPage(model, title: "Plan")
        #expect(await model.flushAll().isEmpty)
        let other = fileStore()
        let seen = try #require(try await other.open().pages.first)
        var external = seen.page
        external.blocks[0].text = "von außen"
        _ = try await other.save(external, basedOn: seen.fingerprint)
        model.updateText("lokal", block: try firstBlock(model, id).id, of: id)
        #expect(await model.flushAll().isEmpty)
        let copy = try #require(model.conflict(for: id)?.copyID)
        model.undo()
        #expect(model.page(copy)?.title == "Plan (Konfliktkopie)" && model.page(copy)?.blocks[0].text == "")
    }

    @Test func failureIsVisibleWithoutAnOpenPage() async throws {
        let store = GatedStore(fileStore())
        let model = await openModel(store)
        let id = try await newPage(model, title: "Eintrag")
        #expect(await model.flushAll().isEmpty)
        model.select(nil)
        #expect(model.overallStatus(of: nil) == .saved)
        await store.setFailing(true)
        model.toggleFavorite(id)
        #expect(await model.flushAll() == [id])
        guard case .failed = model.overallStatus(of: nil) else { Issue.record("Fehler bleibt verborgen"); return }
        #expect(model.otherFailures(than: nil).map(\.id) == [id])
    }

    @Test func interruptedDuplicationIsReportedAndKeepsWhatExists() async throws {
        let store = GatedStore(fileStore())
        let model = await openModel(store)
        let id = try await newPage(model, title: "Oben")
        await model.createPage(parentID: id)
        model.select(id)
        await store.holdNext(.create)
        let copying = Task { await model.duplicatePage(id) }
        await store.waitUntilHeld()
        #expect(model.isDuplicating && model.isBusy && model.isWriting)
        // Typing continues while the copy is being written, and a reload has to wait.
        model.updateTitle("Oben neu", of: id)
        await model.reload()
        #expect(model.tree.roots.map(\.title) == ["Oben neu"])
        await store.setFailing(true)
        await store.release()
        await copying.value
        #expect(!model.isBusy && model.errorMessage?.contains("1 von 2") == true)
        #expect(model.tree.roots.map(\.title) == ["Oben neu", "Oben (Kopie)"])
        await store.setFailing(false)
        #expect(await model.flushAll().isEmpty)
        #expect(try await diskPages().count == 3)
    }

    @Test func duplicationDoesNotLeaveAPageOpenedInTheMeantime() async throws {
        let store = GatedStore(fileStore())
        let model = await openModel(store)
        let other = try await newPage(model, title: "Andere")
        let id = try await newPage(model, title: "Oben")
        await store.holdNext(.create)
        let copying = Task { await model.duplicatePage(id) }
        await store.waitUntilHeld()
        model.select(other)
        await store.release()
        await copying.value
        #expect(model.selectedPageID == other && model.tree.roots.count == 3)
    }
}
