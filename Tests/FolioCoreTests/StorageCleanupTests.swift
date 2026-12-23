import Foundation
import Testing
@testable import FolioCore

struct StorageCleanupTests {
    let folder: TemporaryFolder
    init() throws { folder = try TemporaryFolder() }

    private static let noon = Date(timeIntervalSince1970: 1_766_318_400) // 21.12.2025, 12:00 UTC
    private var trash: URL { folder.url.appending(path: "Trash") }

    private func store(files: (any FileAccess)? = nil, now: Date = noon) -> FileWorkspaceStore {
        FileWorkspaceStore(root: folder.workspace, backupRoot: folder.backups, files: files ?? localFiles, now: { now })
    }

    /// Verschiebt in einen Testordner statt in den echten Papierkorb.
    private var localFiles: LocalFileAccess {
        let trash = trash
        return LocalFileAccess(moveToTrash: {
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: $0, to: trash.appending(path: $0.lastPathComponent))
        })
    }

    /// Dateien wirken durch die vorgestellte Uhr alt genug.
    private func laterStore(files: (any FileAccess)? = nil) -> FileWorkspaceStore {
        store(files: files, now: Date().addingTimeInterval(30 * 86_400))
    }

    private func names(in url: URL) -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [])
    }

    private func writeBackups(_ names: [String], in path: String) throws -> URL {
        let directory = folder.backups.appending(path: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in names { try Data("12345".utf8).write(to: directory.appending(path: name)) }
        return directory
    }

    // MARK: Sicherungen

    @Test func missingBackupFolderCountsAsEmpty() async throws {
        let store = store()
        _ = try await store.open()
        #expect(try await store.backupReport() == BackupReport(total: [], removable: []))
    }

    @Test func thinningKeepsLastDayAndNewestPerEarlierDay() async throws {
        let store = store()
        let workspaceID = try await store.open().workspaceID
        let old = ["20251219-080000000-aaaaaaaa.json", "20251219-090000000-bbbbbbbb.json",
                   "20251220-080000000-cccccccc.json", "20251220-110000000-dddddddd.json"]
        let recent = ["20251220-120000000-eeeeeeee.json", "20251221-100000000-ffffffff.json", "20251221-110000000-00000000.json"]
        let directory = try writeBackups(old + recent, in: "\(workspaceID.uuidString)/\(UUID().uuidString)")
        let report = try await store.backupReport()
        #expect(report.total.count == 7 && report.total.reduce(0) { $0 + $1.size } == 35)
        // Vom 20.12. bleibt die neueste, sie liegt innerhalb der letzten 24 Stunden.
        #expect(Set(report.removable.map(\.url.lastPathComponent)) == [old[0], old[2], old[3]])

        #expect(try await store.removeBackups(report.removable) == 3)
        #expect(names(in: directory) == Set([old[1]] + recent))
        #expect(try await store.backupReport().removable.isEmpty)
    }

    @Test func thinningIgnoresRescueCopiesOtherWorkspacesAndForeignFiles() async throws {
        let store = store()
        let workspaceID = try await store.open().workspaceID
        let old = ["20251201-080000000-aaaaaaaa.json", "20251201-090000000-bbbbbbbb.json"]
        let rescue = try writeBackups(old, in: "Rescue")
        let other = try writeBackups(old, in: "\(UUID().uuidString)/\(UUID().uuidString)")
        let foreign = try writeBackups(old, in: "\(workspaceID.uuidString)/Eigene Kopien")
        let page = try writeBackups(["Notiz.json", "20251201-alt.json"], in: "\(workspaceID.uuidString)/\(UUID().uuidString)")
        #expect(try await store.backupReport() == BackupReport(total: [], removable: []))
        // Auch eine untergeschobene Liste löscht nichts davon.
        let files = [rescue, other, foreign].flatMap { folder in old.map { StoredFile(url: folder.appending(path: $0), size: 5) } }
        #expect(try await store.removeBackups(files) == 0)
        #expect([rescue, other, foreign, page].allSatisfy { names(in: $0).count == 2 })
    }

    @Test func savingStillCreatesRecognizedBackups() async throws {
        let store = store()
        _ = try await store.open()
        let page = try await store.create(Page(title: "Alt"))
        var draft = page.page; draft.title = "Neu"
        _ = try await store.save(draft, basedOn: page.fingerprint)
        #expect(try await store.backupReport().total.count == 1)
    }

    // MARK: Ungenutzte Dateien

    @Test func onlyUnreferencedFolioFilesAreUnused() async throws {
        let store = laterStore()
        _ = try await store.open()
        let image = try await store.addAsset(Data("a".utf8), fileExtension: "png")
        let cover = try await store.addAsset(Data("b".utf8), fileExtension: "png")
        let trashed = try await store.addAsset(Data("c".utf8), fileExtension: "pdf")
        let draft = try await store.addAsset(Data("d".utf8), fileExtension: "pdf")
        let unused = try await store.addAsset(Data("efg".utf8), fileExtension: "pdf")
        var block = Block(kind: .image); block.asset = image.lowercased()
        var page = Page(title: "Bild", blocks: [block]); page.cover = PageCover(asset: cover)
        _ = try await store.create(page)
        var file = Block(kind: .file, text: "Akte"); file.asset = trashed
        var old = Page(title: "Weg", blocks: [file]); old.trashedAt = Date(timeIntervalSince1970: 0)
        _ = try await store.create(old)
        let assets = folder.workspace.appending(path: "Assets")
        try Data("fremd".utf8).write(to: assets.appending(path: "Urlaub.png"))

        let found = try await store.unusedAssets(alsoUsed: [draft])
        #expect(found.map(\.url.lastPathComponent) == [unused] && found.map(\.size) == [3])
        #expect(try await store.trashAssets(found, alsoUsed: [draft]) == 1)
        #expect(names(in: assets) == [image, cover, trashed, draft, "Urlaub.png"])
        #expect(names(in: trash) == [unused])
    }

    @Test func recentlyAddedFilesAreNotReported() async throws {
        let store = store(now: Date().addingTimeInterval(6 * 86_400))
        _ = try await store.open()
        // Das Änderungsdatum des Originals sagt nichts darüber, seit wann die Kopie hier liegt.
        let source = folder.url.appending(path: "Alt.pdf")
        try Data("alt".utf8).write(to: source)
        let past = Date(timeIntervalSince1970: 0)
        try FileManager.default.setAttributes([.modificationDate: past, .creationDate: past], ofItemAtPath: source.path)
        _ = try await store.addAsset(copying: source)
        #expect(try await store.unusedAssets(alsoUsed: []).isEmpty)
    }

    @Test func fileUsedAgainAfterMeasuringStays() async throws {
        let store = laterStore()
        _ = try await store.open()
        let name = try await store.addAsset(Data("a".utf8), fileExtension: "pdf")
        let found = try await store.unusedAssets(alsoUsed: [])
        #expect(found.count == 1)
        var block = Block(kind: .file, text: "Akte"); block.asset = name
        _ = try await store.create(Page(title: "Neu", blocks: [block]))
        #expect(try await store.trashAssets(found, alsoUsed: []) == 0)
        #expect(names(in: folder.workspace.appending(path: "Assets")) == [name])
    }

    @Test func unreadablePagePreventsCleanup() async throws {
        let store = laterStore()
        _ = try await store.open()
        let name = try await store.addAsset(Data("a".utf8), fileExtension: "pdf")
        let found = try await store.unusedAssets(alsoUsed: [])
        try Data("{".utf8).write(to: folder.pageURL(UUID()))
        await #expect(throws: WorkspaceError.assetUseUnknown) { try await store.unusedAssets(alsoUsed: []) }
        await #expect(throws: WorkspaceError.assetUseUnknown) { try await store.trashAssets(found, alsoUsed: []) }
        #expect(names(in: folder.workspace.appending(path: "Assets")) == [name])
    }

    @Test func pendingAssetIsSkipped() async throws {
        let faulty = FaultyFileAccess()
        let store = laterStore(files: faulty)
        _ = try await store.open()
        let name = try await store.addAsset(Data("a".utf8), fileExtension: "pdf")
        faulty.pendingNames = [name]
        #expect(try await store.unusedAssets(alsoUsed: []).isEmpty)
    }
}
