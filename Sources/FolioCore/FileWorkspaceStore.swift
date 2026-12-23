import Foundation

public actor FileWorkspaceStore: WorkspaceStore {
    let root: URL
    let backupRoot: URL
    let files: any FileAccess
    let now: @Sendable () -> Date
    private let conflictSuffix: String
    var workspaceID: UUID?

    private var manifestURL: URL { root.appending(path: "workspace.json") }
    private var pagesURL: URL { root.appending(path: "Pages", directoryHint: .isDirectory) }

    public init(
        root: URL, backupRoot: URL, files: any FileAccess = LocalFileAccess(),
        conflictSuffix: String = "Konfliktkopie", now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.root = root
        self.backupRoot = backupRoot
        self.files = files
        self.conflictSuffix = conflictSuffix
        self.now = now
    }

    // MARK: Folders

    /// A workspace from someone else could use a linked folder to show private files or to write somewhere else.
    static func refuseLink(_ folder: URL) throws {
        let type = try? FileManager.default.attributesOfItem(atPath: folder.path)[.type]
        if type as? FileAttributeType == .typeSymbolicLink { throw WorkspaceError.linkedFolder }
    }

    private func checkPagesFolder() throws {
        try Self.refuseLink(pagesURL)
        guard files.state(of: pagesURL) == .available else { throw WorkspaceError.pagesFolderMissing }
    }

    // MARK: Reading

    public func open() throws -> WorkspaceSnapshot {
        switch files.state(of: manifestURL) {
        case .notDownloaded:
            try? files.requestDownload(of: manifestURL)
            throw WorkspaceError.workspaceNotDownloaded
        case .missing:
            guard try files.list(root).allSatisfy({ $0 == ".DS_Store" }) else { throw WorkspaceError.notAWorkspace }
            try files.createDirectory(pagesURL)
            do {
                let data = try PageCodec.encode(WorkspaceManifest())
                try files.coordinateWriting(at: manifestURL) { try files.createFile(data, at: $0) }
            } catch {
                // Otherwise the folder would no longer count as empty on the next attempt.
                if (try? files.list(pagesURL))?.isEmpty == true { try? files.removeFile(pagesURL) }
                throw error
            }
        case .available:
            break
        }
        do {
            workspaceID = try PageCodec.decodeManifest(readFile(manifestURL)).workspaceID
        } catch let error as PageFormatError {
            throw WorkspaceError.manifestUnreadable(error)
        }
        return try load()
    }

    public func load() throws -> WorkspaceSnapshot {
        guard let workspaceID else { throw WorkspaceError.notOpened }
        try checkPagesFolder()
        var snapshot = WorkspaceSnapshot(workspaceID: workspaceID, pages: [], problems: [], unresolvedConflicts: [])
        for name in try files.list(pagesURL) where !name.hasPrefix(".") {
            let url = pagesURL.appending(path: name)
            do {
                let loaded = try loadPage(url)
                snapshot.pages.append(loaded)
                if files.hasUnresolvedConflicts(at: url) { snapshot.unresolvedConflicts.insert(loaded.page.id) }
            } catch {
                // Deleted between listing and reading: not a problem, but a missing page.
                if files.state(of: url) == .missing { continue }
                snapshot.problems.append(PageProblem(fileName: name, reason: Self.reason(for: error)))
            }
        }
        return snapshot
    }

    private struct UnexpectedFile: Error {}

    private func loadPage(_ url: URL) throws -> LoadedPage {
        guard url.pathExtension == "json" else { throw UnexpectedFile() }
        guard files.state(of: url) != .notDownloaded else { throw WorkspaceError.pageNotDownloaded }
        return try Self.decode(readFile(url), at: url)
    }

    private static func decode(_ data: Data, at url: URL) throws -> LoadedPage {
        let page = try PageCodec.decode(data)
        guard url.lastPathComponent == fileName(page.id) else { throw PageFormatError.identifierMismatch }
        return LoadedPage(page: page, fingerprint: Fingerprint(data))
    }

    private static func reason(for error: any Error) -> PageProblem.Reason {
        switch error {
        case let error as PageFormatError: .format(error)
        case WorkspaceError.pageNotDownloaded: .notDownloaded
        case is UnexpectedFile, WorkspaceError.notARegularFile: .unexpectedFile
        default: .unreadable(error.localizedDescription)
        }
    }

    private func readFile(_ url: URL) throws -> Data {
        try files.coordinateReading(at: url) { try files.read($0) }
    }

    // MARK: Writing

    /// Never writes a page that Folio could not open again.
    private func readableData(_ page: Page) throws -> Data {
        let data = try PageCodec.encode(page)
        _ = try PageCodec.decode(data)
        return data
    }

    public func create(_ page: Page) throws -> LoadedPage {
        guard workspaceID != nil else { throw WorkspaceError.notOpened }
        // Do not recreate a vanished folder: it may still be in iCloud.
        try checkPagesFolder()
        let data = try readableData(page)
        try files.coordinateWriting(at: pageURL(page.id)) { url in
            guard files.state(of: url) == .missing else { throw WorkspaceError.fileExists }
            try files.createFile(data, at: url)
        }
        return LoadedPage(page: page, fingerprint: Fingerprint(data))
    }

    public func save(_ page: Page, basedOn fingerprint: Fingerprint) throws -> SaveOutcome {
        guard let workspaceID else { throw WorkspaceError.notOpened }
        try checkPagesFolder()
        var next = page
        next.revision = UUID()
        let data = try readableData(next)

        // Comparing and replacing happen within the same coordination.
        let changed: ChangedFile? = try files.coordinateWriting(at: pageURL(page.id)) { url in
            switch files.state(of: url) {
            case .missing: return ChangedFile(data: nil)
            case .notDownloaded: throw WorkspaceError.pageNotDownloaded
            case .available: break
            }
            let current = try files.read(url)
            guard Fingerprint(current) == fingerprint else { return ChangedFile(data: current) }
            try backUp(current, pageID: page.id, workspaceID: workspaceID)
            try files.replaceFile(data, at: url)
            return nil
        }
        guard let changed else { return .saved(LoadedPage(page: next, fingerprint: Fingerprint(data))) }

        let current = changed.data.flatMap { try? Self.decode($0, at: pageURL(page.id)) }
        if let current, current.page.hasSameContent(as: page) { return .saved(current) }
        var copy = page
        copy.id = UUID()
        copy.revision = UUID()
        copy.title = Page.conflictTitle(for: page.title, suffix: conflictSuffix)
        return .conflict(copy: try create(copy), current: current)
    }

    public func delete(_ id: UUID, basedOn fingerprint: Fingerprint) throws {
        guard let workspaceID else { throw WorkspaceError.notOpened }
        try Self.refuseLink(pagesURL)
        try files.coordinateWriting(at: pageURL(id)) { url in
            switch files.state(of: url) {
            case .missing: return
            case .notDownloaded: throw WorkspaceError.pageNotDownloaded
            case .available: break
            }
            let current = try files.read(url)
            guard Fingerprint(current) == fingerprint else { throw WorkspaceError.changedExternally }
            try backUp(current, pageID: id, workspaceID: workspaceID)
            try files.removeFile(url)
        }
    }

    // MARK: Images and files

    var assetsURL: URL { root.appending(path: "Assets", directoryHint: .isDirectory) }

    public func addAsset(_ data: Data, fileExtension: String) throws -> String {
        guard workspaceID != nil else { throw WorkspaceError.notOpened }
        try checkPagesFolder()
        let name = "\(UUID().uuidString).\(fileExtension.lowercased())"
        guard AssetName.isValid(name) else { throw WorkspaceError.invalidAssetName }
        try Self.refuseLink(assetsURL)
        try files.createDirectory(assetsURL)
        try files.coordinateWriting(at: assetsURL.appending(path: name)) { try files.createFile(data, at: $0) }
        return name
    }

    public func addAsset(copying source: URL) async throws -> String {
        guard workspaceID != nil else { throw WorkspaceError.notOpened }
        try checkPagesFolder()
        let source = source.resolvingSymlinksInPath()
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw WorkspaceError.notAFile }
        let name = UUID().uuidString + (source.pathExtension.isEmpty ? "" : "." + source.pathExtension.lowercased())
        guard AssetName.isValid(name) else { throw WorkspaceError.invalidAssetName }
        try Self.refuseLink(assetsURL)
        try files.createDirectory(assetsURL)
        try await copy(from: source, to: assetsURL.appending(path: name))
        return name
    }

    public func copyAsset(_ name: String, to destination: URL) async throws {
        guard AssetName.isValid(name) else { throw WorkspaceError.invalidAssetName }
        try Self.refuseLink(assetsURL)
        let url = assetsURL.appending(path: name)
        switch files.state(of: url) {
        case .missing: throw WorkspaceError.assetMissing
        case .notDownloaded:
            try? files.requestDownload(of: url)
            throw WorkspaceError.pageNotDownloaded
        case .available: try await copy(from: url, to: destination)
        }
    }

    /// Outside the actor, so that a large file does not hold up saving pages.
    private func copy(from source: URL, to destination: URL) async throws {
        let files = files
        try await Task.detached {
            try files.coordinateReading(at: source) { source in
                try files.coordinateWriting(at: destination) { try files.copyFile(from: source, to: $0) }
            }
        }.value
    }

    public func assetData(_ name: String) throws -> Data {
        guard AssetName.isValid(name) else { throw WorkspaceError.invalidAssetName }
        try Self.refuseLink(assetsURL)
        let url = assetsURL.appending(path: name)
        if files.state(of: url) == .notDownloaded {
            try? files.requestDownload(of: url)
            throw WorkspaceError.pageNotDownloaded
        }
        return try readFile(url)
    }

    private struct ChangedFile { let data: Data? }

    private func backUp(_ data: Data, pageID: UUID, workspaceID: UUID) throws {
        let directory = backupRoot.appending(path: "\(workspaceID.uuidString)/\(pageID.uuidString)")
        try files.createDirectory(directory)
        let url = directory.appending(path: "\(timestamp())-\(Fingerprint(data).value.prefix(8)).json")
        // The same name means the same time and the same content.
        if files.state(of: url) == .missing { try files.createFile(data, at: url) }
    }

    public func writeRescueCopy(of page: Page) throws -> URL {
        let directory = backupRoot.appending(path: "Rescue")
        try files.createDirectory(directory)
        let url = directory.appending(path: "\(timestamp())-\(UUID().uuidString.prefix(8))-\(page.id.uuidString).json")
        try files.createFile(PageCodec.encode(page), at: url)
        return url
    }

    public func requestDownload(fileName: String) throws {
        try files.requestDownload(of: pagesURL.appending(path: fileName))
    }

    private func timestamp() -> String { Self.timestamp(now()) }

    /// Alphabetical order is also chronological order.
    static func timestamp(_ date: Date) -> String {
        date.formatted(.verbatim(
            "\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)\(secondFraction: .fractional(3))",
            timeZone: .gmt, calendar: Calendar(identifier: .gregorian)
        ))
    }

    private static func fileName(_ id: UUID) -> String { "\(id.uuidString).json" }
    private func pageURL(_ id: UUID) -> URL { pagesURL.appending(path: Self.fileName(id)) }
}
