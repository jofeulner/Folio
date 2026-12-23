import Foundation

public enum FileState: Equatable, Sendable {
    case missing, notDownloaded, available
}

public struct FileDetails: Equatable, Sendable {
    public let size: Int
    /// Latest known date: created, modified or added to the folder. nil if the system provides none.
    public let latestDate: Date?
}

/// All file operations of the store, so that tests can inject errors.
public protocol FileAccess: Sendable {
    func coordinateReading<T>(at url: URL, _ body: (URL) throws -> T) throws -> T
    func coordinateWriting<T>(at url: URL, _ body: (URL) throws -> T) throws -> T
    /// File names, with iCloud placeholders under their actual names.
    func list(_ directory: URL) throws -> [String]
    func state(of url: URL) -> FileState
    func read(_ url: URL) throws -> Data
    func createDirectory(_ url: URL) throws
    /// Fails if something already exists at the destination.
    func createFile(_ data: Data, at url: URL) throws
    /// Copies without loading the file into memory. Fails if something already exists at the destination.
    func copyFile(from source: URL, to url: URL) throws
    /// Replaces an existing file atomically.
    func replaceFile(_ data: Data, at url: URL) throws
    func removeFile(_ url: URL) throws
    /// Moves the file to the system trash.
    func trashFile(_ url: URL) throws
    func details(of url: URL) throws -> FileDetails
    func hasUnresolvedConflicts(at url: URL) -> Bool
    func requestDownload(of url: URL) throws
}

public struct LocalFileAccess: FileAccess {
    private let presenter: (any NSFilePresenter & Sendable)?

    private let moveToTrash: @Sendable (URL) throws -> Void

    /// Our own writes do not trigger a notification for the given presenter.
    public init(
        presenter: (any NSFilePresenter & Sendable)? = nil,
        moveToTrash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) {
        self.presenter = presenter
        self.moveToTrash = moveToTrash
    }

    public func coordinateReading<T>(at url: URL, _ body: (URL) throws -> T) throws -> T {
        try Self.refuseSpecialFile(url)
        return try coordinated { coordinator, error, accept in
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: error) { actual in
                accept(Result { try body(actual) })
            }
        }
    }

    public func coordinateWriting<T>(at url: URL, _ body: (URL) throws -> T) throws -> T {
        try Self.refuseSpecialFile(url)
        return try coordinated { coordinator, error, accept in
            coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: error) { actual in
                accept(Result { try body(actual) })
            }
        }
    }

    /// The coordinator opens the file itself and would wait forever for a pipe. A link could lead to one.
    private static func refuseSpecialFile(_ url: URL) throws {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return }
        guard [S_IFREG, S_IFDIR].contains(info.st_mode & S_IFMT) else { throw WorkspaceError.notARegularFile }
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

    /// ".Seite.json.icloud" stands for "Seite.json" that is not downloaded.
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
        // Fresh URL, because resource values are cached on the instance.
        let values = try? URL(filePath: url.path)
            .resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        let pending = values?.isUbiquitousItem == true && values?.ubiquitousItemDownloadingStatus == .notDownloaded
        return pending ? .notDownloaded : .available
    }

    public func read(_ url: URL) throws -> Data {
        let handle = try Self.openRegularFile(url)
        defer { try? handle.close() }
        return try handle.readToEnd() ?? Data()
    }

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
        try Self.copyContents(of: source, to: temporary)
        try FileManager.default.moveItem(at: temporary, to: url)
    }

    /// Works on open files only, so that a link in place of the source or the copy never affects its target.
    static func copyContents(of source: URL, to temporary: URL, cloning: Bool = true) throws {
        let input = try openRegularFile(source)
        defer { try? input.close() }
        // Cloning takes no extra space but only works within one volume.
        if !cloning || fclonefileat(input.fileDescriptor, AT_FDCWD, temporary.path, 0) != 0 {
            let output = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard output >= 0 else { throw fileError(.fileWriteUnknown, temporary) }
            defer { close(output) }
            let parts = copyfile_flags_t(COPYFILE_DATA | COPYFILE_XATTR | COPYFILE_STAT)
            guard fcopyfile(input.fileDescriptor, output, nil, parts) == 0 else { throw fileError(.fileWriteUnknown, temporary) }
        }
        let copy = try openRegularFile(temporary)
        defer { try? copy.close() }
        var info = stat()
        // Otherwise a locked or append-only file could not be moved into place.
        guard fstat(copy.fileDescriptor, &info) == 0,
              fchflags(copy.fileDescriptor, info.st_flags & ~UInt32(UF_IMMUTABLE | UF_APPEND)) == 0,
              fchmod(copy.fileDescriptor, 0o644) == 0 else { throw fileError(.fileWriteUnknown, temporary) }
        try copy.synchronize()
    }

    /// Refuses links, folders and special files. A workspace from someone else could use a link to point at private files.
    private static func openRegularFile(_ url: URL) throws -> FileHandle {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            switch errno {
            case ELOOP: throw WorkspaceError.notARegularFile
            case ENOENT: throw fileError(.fileReadNoSuchFile, url)
            case EACCES, EPERM: throw fileError(.fileReadNoPermission, url)
            default: throw fileError(.fileReadUnknown, url)
            }
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw WorkspaceError.notARegularFile }
        return handle
    }

    private static func fileError(_ code: CocoaError.Code, _ url: URL) -> CocoaError {
        let cause = NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        return CocoaError(code, userInfo: [NSFilePathErrorKey: url.path, NSUnderlyingErrorKey: cause])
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
