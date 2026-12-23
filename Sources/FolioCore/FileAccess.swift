import Foundation

public enum FileState: Equatable, Sendable {
    case missing, notDownloaded, available
}

public struct FileDetails: Equatable, Sendable {
    public let size: Int
    /// Jüngstes bekanntes Datum: angelegt, geändert oder in den Ordner gelegt. nil, wenn das System keines nennt.
    public let latestDate: Date?
}

/// Alle Dateioperationen des Stores, damit Tests Fehler einspeisen können.
public protocol FileAccess: Sendable {
    func coordinateReading<T>(at url: URL, _ body: (URL) throws -> T) throws -> T
    func coordinateWriting<T>(at url: URL, _ body: (URL) throws -> T) throws -> T
    /// Dateinamen, iCloud-Platzhalter unter ihrem eigentlichen Namen.
    func list(_ directory: URL) throws -> [String]
    func state(of url: URL) -> FileState
    func read(_ url: URL) throws -> Data
    func createDirectory(_ url: URL) throws
    /// Scheitert, wenn am Ziel bereits etwas liegt.
    func createFile(_ data: Data, at url: URL) throws
    /// Kopiert, ohne die Datei in den Speicher zu laden. Scheitert, wenn am Ziel bereits etwas liegt.
    func copyFile(from source: URL, to url: URL) throws
    /// Ersetzt eine vorhandene Datei atomar.
    func replaceFile(_ data: Data, at url: URL) throws
    func removeFile(_ url: URL) throws
    /// Bewegt die Datei in den Papierkorb des Systems.
    func trashFile(_ url: URL) throws
    func details(of url: URL) throws -> FileDetails
    func hasUnresolvedConflicts(at url: URL) -> Bool
    func requestDownload(of url: URL) throws
}

public struct LocalFileAccess: FileAccess {
    private let presenter: (any NSFilePresenter & Sendable)?

    private let moveToTrash: @Sendable (URL) throws -> Void

    /// Eigene Schreibvorgänge lösen beim übergebenen Presenter keine Meldung aus.
    public init(
        presenter: (any NSFilePresenter & Sendable)? = nil,
        moveToTrash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) {
        self.presenter = presenter
        self.moveToTrash = moveToTrash
    }

    public func coordinateReading<T>(at url: URL, _ body: (URL) throws -> T) throws -> T {
        try coordinated { coordinator, error, accept in
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: error) { actual in
                accept(Result { try body(actual) })
            }
        }
    }

    public func coordinateWriting<T>(at url: URL, _ body: (URL) throws -> T) throws -> T {
        try coordinated { coordinator, error, accept in
            coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: error) { actual in
                accept(Result { try body(actual) })
            }
        }
    }

    private func coordinated<T>(
        _ run: (NSFileCoordinator, NSErrorPointer, (Result<T, any Error>) -> Void) -> Void
    ) throws -> T {
        var coordinationError: NSError?
        var result: Result<T, any Error>?
        run(NSFileCoordinator(filePresenter: presenter), &coordinationError) { result = $0 }
        if let result { return try result.get() }
        throw coordinationError ?? CocoaError(.fileReadUnknown)
    }

    public func list(_ directory: URL) throws -> [String] {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        return Set(names.map(Self.resolvedName)).sorted()
    }

    /// ".Seite.json.icloud" steht für das nicht geladene "Seite.json".
    private static func resolvedName(_ name: String) -> String {
        guard name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > 8 else { return name }
        return String(name.dropFirst().dropLast(7))
    }

    private static func placeholder(for url: URL) -> URL {
        url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).icloud")
    }

    public func state(of url: URL) -> FileState {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return FileManager.default.fileExists(atPath: Self.placeholder(for: url).path) ? .notDownloaded : .missing
        }
        // Frische URL, weil Ressourcenwerte an der Instanz zwischengespeichert werden.
        let values = try? URL(filePath: url.path)
            .resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        let pending = values?.isUbiquitousItem == true && values?.ubiquitousItemDownloadingStatus == .notDownloaded
        return pending ? .notDownloaded : .available
    }

    public func read(_ url: URL) throws -> Data { try Data(contentsOf: url) }

    public func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    public func createFile(_ data: Data, at url: URL) throws {
        try withTemporaryFile(data, near: url) { try FileManager.default.moveItem(at: $0, to: url) }
    }

    public func replaceFile(_ data: Data, at url: URL) throws {
        try withTemporaryFile(data, near: url) { _ = try FileManager.default.replaceItemAt(url, withItemAt: $0) }
    }

    public func copyFile(from source: URL, to url: URL) throws {
        let directory = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let temporary = directory.appending(path: url.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: temporary)
        // Eine im Finder geschützte Datei ließe sich sonst nicht an ihren Platz bewegen.
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: temporary.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: temporary.path)
        let handle = try FileHandle(forWritingTo: temporary)
        defer { try? handle.close() }
        try handle.synchronize()
        try FileManager.default.moveItem(at: temporary, to: url)
    }

    private func withTemporaryFile(_ data: Data, near url: URL, _ body: (URL) throws -> Void) throws {
        let directory = try FileManager.default.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let temporary = directory.appending(path: url.lastPathComponent)
        try data.write(to: temporary)
        let handle = try FileHandle(forWritingTo: temporary)
        defer { try? handle.close() }
        try handle.synchronize()
        try body(temporary)
    }

    public func removeFile(_ url: URL) throws { try FileManager.default.removeItem(at: url) }

    public func trashFile(_ url: URL) throws { try moveToTrash(url) }

    public func details(of url: URL) throws -> FileDetails {
        let values = try URL(filePath: url.path)
            .resourceValues(forKeys: [.fileSizeKey, .creationDateKey, .contentModificationDateKey, .addedToDirectoryDateKey])
        let dates = [values.creationDate, values.contentModificationDate, values.addedToDirectoryDate]
        return FileDetails(size: values.fileSize ?? 0, latestDate: dates.compactMap { $0 }.max())
    }

    public func hasUnresolvedConflicts(at url: URL) -> Bool {
        !(NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).isEmpty
    }

    public func requestDownload(of url: URL) throws {
        try FileManager.default.startDownloadingUbiquitousItem(at: url)
    }
}
