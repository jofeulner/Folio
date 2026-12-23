import Foundation
import Testing
@testable import FolioCore

struct FileWorkspaceStoreTests {
    let folder: TemporaryFolder
    init() throws { folder = try TemporaryFolder() }

    private func files(in url: URL) -> [String] {
        (FileManager.default.enumerator(atPath: url.path)?.allObjects as? [String]) ?? []
    }

    @Test func newPageSurvivesRestart() async throws {
        let first = folder.store()
        let opened = try await first.open()
        #expect(opened.pages.isEmpty)
        let parent = try await first.create(Page(title: "Reise"))
        var child = try await first.create(Page(parentID: parent.page.id, title: "Reise"))
        child.page.title = "Gepäck"
        child.page.blocks = [Block(kind: .heading2, text: "Tasche"), Block(kind: .task, text: "Hüte", checked: true)]
        guard case .saved(let saved) = try await first.save(child.page, basedOn: child.fingerprint) else {
            Issue.record("Unerwarteter Konflikt"); return
        }
        #expect(saved.page.revision != child.page.revision)

        let again = try await folder.store().open()
        #expect(again.workspaceID == opened.workspaceID)
        #expect(Set(again.pages.map(\.page)) == [parent.page, saved.page])
        #expect(again.problems.isEmpty)
    }

    @Test func finderMetadataCountsAsEmpty() async throws {
        try Data().write(to: folder.workspace.appending(path: ".DS_Store"))
        #expect(try await folder.store().open().pages.isEmpty)
    }

    @Test func refusesForeignFolderWithoutTouchingIt() async throws {
        try Data("privat".utf8).write(to: folder.workspace.appending(path: "fremd.txt"))
        await #expect(throws: WorkspaceError.notAWorkspace) { try await folder.store().open() }
        #expect(files(in: folder.workspace) == ["fremd.txt"])
    }

    @Test func pendingManifestIsNotAnEmptyWorkspace() async throws {
        try Data().write(to: folder.workspace.appending(path: ".workspace.json.icloud"))
        await #expect(throws: WorkspaceError.workspaceNotDownloaded) { try await folder.store().open() }
        #expect(files(in: folder.workspace) == [".workspace.json.icloud"])
    }

    @Test func missingPagesFolderIsReported() async throws {
        _ = try await folder.store().open()
        try FileManager.default.removeItem(at: folder.workspace.appending(path: "Pages"))
        await #expect(throws: WorkspaceError.pagesFolderMissing) { try await folder.store().open() }
    }

    @Test func unreadablePagesStayByteIdentical() async throws {
        let store = folder.store()
        _ = try await store.open()
        let good = try await store.create(Page(title: "Gut"))
        let future = String(decoding: try PageCodec.encode(Page()), as: UTF8.self)
            .replacingOccurrences(of: "\"schemaVersion\" : 2", with: "\"schemaVersion\" : 99")
        let contents: [String: Data] = [
            "\(UUID().uuidString).json": Data("{ defekt".utf8),
            "\(UUID().uuidString).json": Data(future.utf8),
            "\(UUID().uuidString).json": try PageCodec.encode(Page(title: "Falscher Name")),
            "notiz 2.json": Data("{}".utf8),
        ]
        for (name, data) in contents { try data.write(to: folder.workspace.appending(path: "Pages/\(name)")) }

        let snapshot = try await store.load()
        #expect(snapshot.pages.map(\.page) == [good.page])
        #expect(Set(snapshot.problems.map(\.fileName)) == Set(contents.keys))
        #expect(snapshot.problems.contains { $0.reason == .format(.unsupportedSchemaVersion(99)) })
        for (name, data) in contents {
            #expect(try Data(contentsOf: folder.workspace.appending(path: "Pages/\(name)")) == data)
        }
    }

    @Test func secondWriterGetsConflictCopy() async throws {
        let a = folder.store(), b = folder.store()
        _ = try await a.open()
        let base = try await a.create(Page(title: "Plan", blocks: [Block(text: "alt")]))
        let seenByB = try #require(try await b.open().pages.first)

        var fromA = base.page; fromA.blocks[0].text = "von A"
        var fromB = seenByB.page; fromB.blocks[0].text = "von B"
        guard case .saved(let savedA) = try await a.save(fromA, basedOn: base.fingerprint) else {
            Issue.record("A sollte speichern"); return
        }
        guard case .conflict(let copy, let current) = try await b.save(fromB, basedOn: seenByB.fingerprint) else {
            Issue.record("B sollte einen Konflikt melden"); return
        }
        #expect(current == savedA)
        #expect(copy.page.id != base.page.id)
        #expect(copy.page.title == "Plan (Konfliktkopie)")
        #expect(copy.page.blocks[0].text == "von B")
        #expect(Set(try await a.load().pages.map(\.page.blocks[0].text)) == ["von A", "von B"])
    }

    @Test func externalDeletionKeepsDraftWithoutRecreatingOriginal() async throws {
        let store = folder.store()
        _ = try await store.open()
        let page = try await store.create(Page(title: "Weg"))
        try FileManager.default.removeItem(at: folder.pageURL(page.page.id))
        var draft = page.page; draft.blocks[0].text = "Entwurf"
        guard case .conflict(let copy, let current) = try await store.save(draft, basedOn: page.fingerprint) else {
            Issue.record("Konflikt erwartet"); return
        }
        #expect(current == nil)
        #expect(copy.page.blocks[0].text == "Entwurf")
        #expect(!FileManager.default.fileExists(atPath: folder.pageURL(page.page.id).path))
    }

    @Test func identicalExternalContentIsNoConflict() async throws {
        let store = folder.store()
        _ = try await store.open()
        let base = try await store.create(Page(title: "Alt"))
        var draft = base.page; draft.title = "Neu"
        guard case .saved(let first) = try await store.save(draft, basedOn: base.fingerprint) else { return }
        guard case .saved(let second) = try await store.save(draft, basedOn: base.fingerprint) else {
            Issue.record("Gleicher Inhalt ist kein Konflikt"); return
        }
        #expect(first == second)
    }

    @Test func failedWriteKeepsLastValidState() async throws {
        let faulty = FaultyFileAccess()
        let store = folder.store(files: faulty)
        _ = try await store.open()
        let page = try await store.create(Page(title: "Stabil"))
        let before = try Data(contentsOf: folder.pageURL(page.page.id))
        faulty.failWrites = true
        var draft = page.page; draft.title = "Neu"
        await #expect(throws: SimulatedFailure.self) { try await store.save(draft, basedOn: page.fingerprint) }
        #expect(try Data(contentsOf: folder.pageURL(page.page.id)) == before)
        faulty.failWrites = false
        guard case .saved = try await store.save(draft, basedOn: page.fingerprint) else {
            Issue.record("Zweiter Versuch sollte gelingen"); return
        }
    }

    @Test func savingBacksUpPreviousVersionOutsideWorkspace() async throws {
        let store = folder.store()
        let workspaceID = try await store.open().workspaceID
        let page = try await store.create(Page(title: "Alt"))
        let before = try Data(contentsOf: folder.pageURL(page.page.id))
        var draft = page.page; draft.title = "Neu"
        _ = try await store.save(draft, basedOn: page.fingerprint)
        let directory = folder.backups.appending(path: "\(workspaceID.uuidString)/\(page.page.id.uuidString)")
        let backups = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        #expect(backups.count == 1)
        #expect(try Data(contentsOf: backups[0]) == before)
    }

    @Test func pendingPageIsReportedAndNeverOverwritten() async throws {
        let faulty = FaultyFileAccess()
        let store = folder.store(files: faulty)
        _ = try await store.open()
        let page = try await store.create(Page(title: "Wolke"))
        faulty.pendingNames = ["\(page.page.id.uuidString).json"]
        let snapshot = try await store.load()
        #expect(snapshot.pages.isEmpty)
        #expect(snapshot.problems.map(\.reason) == [.notDownloaded])
        await #expect(throws: WorkspaceError.pageNotDownloaded) {
            try await store.save(page.page, basedOn: page.fingerprint)
        }
    }

    @Test func createNeverOverwrites() async throws {
        let store = folder.store()
        _ = try await store.open()
        let page = try await store.create(Page(title: "Eins"))
        await #expect(throws: (any Error).self) { try await store.create(page.page) }
        #expect(try await store.load().pages == [page])
    }

    @Test func versionOneFileStaysUntouchedUntilEdited() async throws {
        let store = folder.store()
        let workspaceID = try await store.open().workspaceID
        let id = UUID()
        let old = Data("""
        {"schemaVersion":1,"id":"\(id.uuidString)","parentID":null,"title":"Alt","revision":"\(UUID().uuidString)",
        "blocks":[{"id":"\(UUID().uuidString)","kind":"heading","text":"Kopf"}]}
        """.utf8)
        try old.write(to: folder.pageURL(id))
        let loaded = try #require(try await store.load().pages.first)
        #expect(loaded.page.blocks[0].kind == .heading2)
        #expect(try Data(contentsOf: folder.pageURL(id)) == old)

        var draft = loaded.page; draft.title = "Neu"
        guard case .saved = try await store.save(draft, basedOn: loaded.fingerprint) else {
            Issue.record("Übernahme ist kein Konflikt"); return
        }
        let backups = folder.backups.appending(path: "\(workspaceID.uuidString)/\(id.uuidString)")
        let backup = try #require(try FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil).first)
        #expect(try Data(contentsOf: backup) == old)
        #expect(try await store.load().pages.first?.page.title == "Neu")
    }

    @Test func deletingBacksUpAndRespectsExternalChanges() async throws {
        let store = folder.store()
        let workspaceID = try await store.open().workspaceID
        let page = try await store.create(Page(title: "Weg"))
        await #expect(throws: WorkspaceError.changedExternally) {
            try await store.delete(page.page.id, basedOn: Fingerprint(Data()))
        }
        try await store.delete(page.page.id, basedOn: page.fingerprint)
        #expect(!FileManager.default.fileExists(atPath: folder.pageURL(page.page.id).path))
        let backups = folder.backups.appending(path: "\(workspaceID.uuidString)/\(page.page.id.uuidString)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: backups.path).count == 1)
    }

    @Test func assetsRoundTripInsideWorkspace() async throws {
        let store = folder.store()
        _ = try await store.open()
        let name = try await store.addAsset(Data("bild".utf8), fileExtension: "PNG")
        #expect(name.hasSuffix(".png"))
        #expect(try await store.assetData(name) == Data("bild".utf8))
        await #expect(throws: WorkspaceError.invalidAssetName) { try await store.assetData("../workspace.json") }
        await #expect(throws: WorkspaceError.invalidAssetName) { try await store.addAsset(Data(), fileExtension: "a/../../b") }
    }

    @Test func copiesProtectedFilesAndLeavesSourceAlone() async throws {
        let store = folder.store()
        _ = try await store.open()
        let source = folder.backups.deletingLastPathComponent().appending(path: "Akte \(UUID().uuidString).PDF")
        try Data("inhalt".utf8).write(to: source)
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: source.path)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: source.path)
        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: source.path)
            try? FileManager.default.removeItem(at: source)
        }
        let name = try await store.addAsset(copying: source)
        #expect(name.hasSuffix(".pdf"))
        #expect(try await store.assetData(name) == Data("inhalt".utf8))
        #expect(try FileManager.default.attributesOfItem(atPath: source.path)[.immutable] as? Bool == true)

        await #expect(throws: WorkspaceError.notAFile) { try await store.addAsset(copying: folder.workspace) }
        await #expect(throws: WorkspaceError.assetMissing) { try await store.copyAsset("fehlt.pdf", to: folder.backups) }
        await #expect(throws: WorkspaceError.invalidAssetName) { try await store.copyAsset("../workspace.json", to: folder.backups) }
    }

    @Test func failedCopyLeavesNoAsset() async throws {
        let access = FaultyFileAccess()
        let store = FileWorkspaceStore(root: folder.workspace, backupRoot: folder.backups, files: access)
        _ = try await store.open()
        access.failWrites = true
        await #expect(throws: SimulatedFailure.self) { try await store.addAsset(copying: folder.workspace.appending(path: "workspace.json")) }
        #expect(!files(in: folder.workspace).contains { $0.hasPrefix("Assets/") })
        access.pendingNames = ["wolke.pdf"]
        await #expect(throws: WorkspaceError.pageNotDownloaded) { try await store.copyAsset("wolke.pdf", to: folder.backups) }
    }

    @Test func rescueCopyIsReadable() async throws {
        let store = folder.store()
        _ = try await store.open()
        let page = Page(title: "Rettung", blocks: [Block(text: "wichtig")])
        let url = try await store.writeRescueCopy(of: page)
        #expect(url.path.hasPrefix(folder.backups.path))
        #expect(try PageCodec.decode(Data(contentsOf: url)) == page)
    }

    // MARK: Links inside the workspace

    /// Private file outside the workspace.
    private func privateFile(_ folder: TemporaryFolder) throws -> URL {
        let url = folder.url.appending(path: "privat.txt")
        try Data("geheim".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return url
    }

    @Test func linkInAssetsLeavesItsTargetAlone() async throws {
        let folder = try TemporaryFolder(), store = folder.store()
        _ = try await store.open()
        let target = try privateFile(folder)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: target.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: target.path) }
        let assets = folder.workspace.appending(path: "Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: assets.appending(path: "a.txt"), withDestinationURL: target)
        let copy = folder.url.appending(path: "kopie.txt")
        await #expect(throws: WorkspaceError.notARegularFile) { try await store.copyAsset("a.txt", to: copy) }
        await #expect(throws: WorkspaceError.notARegularFile) { try await store.assetData("a.txt") }
        let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600 && attributes[.immutable] as? Bool == true)
        #expect((try? FileManager.default.attributesOfItem(atPath: copy.path)) == nil)
    }

    @Test func linkInPagesIsAProblemNotAPage() async throws {
        let folder = try TemporaryFolder(), store = folder.store()
        _ = try await store.open()
        let page = Page(title: "Außerhalb"), outside = folder.url.appending(path: "seite.json")
        try PageCodec.encode(page).write(to: outside)
        try FileManager.default.createSymbolicLink(at: folder.pageURL(page.id), withDestinationURL: outside)
        let snapshot = try await store.load()
        #expect(snapshot.pages.isEmpty && snapshot.problems.map(\.reason) == [.unexpectedFile])
    }

    @Test(arguments: [true, false]) func copyKeepsContentAndOriginButNotLocks(cloning: Bool) throws {
        let folder = try TemporaryFolder(), source = try privateFile(folder), copy = folder.url.appending(path: "kopie.txt")
        let origin = Data("0083;00000000;Test;".utf8)
        #expect(origin.withUnsafeBytes { setxattr(source.path, "com.apple.quarantine", $0.baseAddress, $0.count, 0, 0) } == 0)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: source.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: source.path) }
        try LocalFileAccess.copyContents(of: source, to: copy, cloning: cloning)
        let attributes = try FileManager.default.attributesOfItem(atPath: copy.path)
        #expect(try Data(contentsOf: copy) == Data("geheim".utf8))
        #expect(attributes[.posixPermissions] as? Int == 0o644 && attributes[.immutable] as? Bool == false)
        #expect(getxattr(copy.path, "com.apple.quarantine", nil, 0, 0, 0) > 0)
    }

    @Test func neverReplacesAPageWithSomethingUnreadable() async throws {
        let folder = try TemporaryFolder(), store = folder.store()
        _ = try await store.open()
        let page = Page(title: "Gut")
        let loaded = try await store.create(page)
        var broken = page
        broken.blocks = [Block(kind: .task)]
        broken.blocks[0].checked = nil
        await #expect(throws: PageFormatError.self) { try await store.save(broken, basedOn: loaded.fingerprint) }
        #expect(try Data(contentsOf: folder.pageURL(page.id)) == PageCodec.encode(page))
    }

    @Test func failedSetupCanBeRepeated() async throws {
        let folder = try TemporaryFolder(), files = FaultyFileAccess()
        files.failCreating = true
        await #expect(throws: SimulatedFailure.self) { try await folder.store(files: files).open() }
        files.failCreating = false
        #expect(try await folder.store(files: files).open().pages.isEmpty)
    }

    @Test func linkedAssetsFolderIsRefused() async throws {
        let folder = try TemporaryFolder(), store = folder.store()
        _ = try await store.open()
        let outside = folder.url.appending(path: "Privat"), source = try privateFile(folder)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data("geheim".utf8).write(to: outside.appending(path: "id_rsa"))
        try FileManager.default.createSymbolicLink(at: folder.workspace.appending(path: "Assets"), withDestinationURL: outside)
        let copy = folder.url.appending(path: "kopie.txt")
        await #expect(throws: WorkspaceError.linkedFolder) { try await store.assetData("id_rsa") }
        await #expect(throws: WorkspaceError.linkedFolder) { try await store.copyAsset("id_rsa", to: copy) }
        await #expect(throws: WorkspaceError.linkedFolder) { try await store.addAsset(Data("x".utf8), fileExtension: "png") }
        await #expect(throws: WorkspaceError.linkedFolder) { try await store.addAsset(copying: source) }
        await #expect(throws: WorkspaceError.linkedFolder) { try await store.unusedAssets(alsoUsed: []) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path) == ["id_rsa"])
    }

    @Test func linkedPagesFolderIsRefused() async throws {
        let folder = try TemporaryFolder(), store = folder.store()
        _ = try await store.open()
        let page = Page(title: "A"), loaded = try await store.create(page)
        let pages = folder.workspace.appending(path: "Pages"), outside = folder.url.appending(path: "Woanders")
        try FileManager.default.moveItem(at: pages, to: outside)
        try FileManager.default.createSymbolicLink(at: pages, withDestinationURL: outside)
        await #expect(throws: WorkspaceError.linkedFolder) { try await folder.store().open() }
        await #expect(throws: WorkspaceError.linkedFolder) { try await store.save(page, basedOn: loaded.fingerprint) }
        await #expect(throws: WorkspaceError.linkedFolder) { try await store.create(Page(title: "B")) }
        await #expect(throws: WorkspaceError.linkedFolder) { try await store.delete(page.id, basedOn: loaded.fingerprint) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path).count == 1)
    }

    @Test func specialFileInAssetsDoesNotBlock() async throws {
        let folder = try TemporaryFolder(), store = folder.store()
        _ = try await store.open()
        let assets = folder.workspace.appending(path: "Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        #expect(mkfifo(assets.appending(path: "a.txt").path, 0o600) == 0)
        await #expect(throws: WorkspaceError.notARegularFile) { try await store.assetData("a.txt") }
    }

    @Test(arguments: [true, false]) func copiesAppendOnlyFiles(cloning: Bool) throws {
        let folder = try TemporaryFolder(), source = try privateFile(folder), copy = folder.url.appending(path: "kopie.txt")
        #expect(chflags(source.path, UInt32(UF_APPEND)) == 0)
        defer { chflags(source.path, 0) }
        try LocalFileAccess.copyContents(of: source, to: copy, cloning: cloning)
        #expect(try Data(contentsOf: copy) == Data("geheim".utf8))
        try FileManager.default.removeItem(at: copy)
    }
}
