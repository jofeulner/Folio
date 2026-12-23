import Foundation
@testable import FolioCore

/// Temporary folder that disappears with the test.
final class TemporaryFolder: Sendable {
    let url: URL
    var workspace: URL { url.appending(path: "Workspace") }
    var backups: URL { url.appending(path: "Backups") }

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func store(files: any FileAccess = LocalFileAccess()) -> FileWorkspaceStore {
        FileWorkspaceStore(root: workspace, backupRoot: backups, files: files)
    }

    func pageURL(_ id: UUID) -> URL {
        workspace.appending(path: "Pages/\(id.uuidString).json")
    }
}

struct SimulatedFailure: Error {}

/// Makes writes fail or files appear as not downloaded.
final class FaultyFileAccess: FileAccess, @unchecked Sendable {
    private let base = LocalFileAccess()
    private let lock = NSLock()
    private var _failWrites = false
    private var _failCreating = false
    private var _pendingNames: Set<String> = []

    var failWrites: Bool {
        get { lock.withLock { _failWrites } }
        set { lock.withLock { _failWrites = newValue } }
    }
    /// Only new files fail, removing still works.
    var failCreating: Bool {
        get { lock.withLock { _failCreating } }
        set { lock.withLock { _failCreating = newValue } }
    }
    var pendingNames: Set<String> {
        get { lock.withLock { _pendingNames } }
        set { lock.withLock { _pendingNames = newValue } }
    }

    func coordinateReading<T>(at url: URL, _ body: (URL) throws -> T) throws -> T {
        try base.coordinateReading(at: url, body)
    }
    func coordinateWriting<T>(at url: URL, _ body: (URL) throws -> T) throws -> T {
        try base.coordinateWriting(at: url, body)
    }
    func list(_ directory: URL) throws -> [String] { try base.list(directory) }
    func state(of url: URL) -> FileState {
        pendingNames.contains(url.lastPathComponent) ? .notDownloaded : base.state(of: url)
    }
    func read(_ url: URL) throws -> Data { try base.read(url) }
    func createDirectory(_ url: URL) throws { try base.createDirectory(url) }
    func createFile(_ data: Data, at url: URL) throws {
        if failWrites || failCreating { throw SimulatedFailure() }
        try base.createFile(data, at: url)
    }
    func copyFile(from source: URL, to url: URL) throws {
        if failWrites { throw SimulatedFailure() }
        try base.copyFile(from: source, to: url)
    }
    func replaceFile(_ data: Data, at url: URL) throws {
        if failWrites { throw SimulatedFailure() }
        try base.replaceFile(data, at: url)
    }
    func removeFile(_ url: URL) throws {
        if failWrites { throw SimulatedFailure() }
        try base.removeFile(url)
    }
    func details(of url: URL) throws -> FileDetails { try base.details(of: url) }
    func trashFile(_ url: URL) throws { throw SimulatedFailure() }
    func hasUnresolvedConflicts(at url: URL) -> Bool { base.hasUnresolvedConflicts(at: url) }
    func requestDownload(of url: URL) throws { try base.requestDownload(of: url) }
}
