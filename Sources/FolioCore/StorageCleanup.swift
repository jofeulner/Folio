import Foundation

public struct StoredFile: Equatable, Sendable {
    public let url: URL
    public let size: Int

    public init(url: URL, size: Int) {
        self.url = url
        self.size = size
    }
}

public struct BackupReport: Equatable, Sendable {
    public let total: [StoredFile]
    public let removable: [StoredFile]

    public init(total: [StoredFile], removable: [StoredFile]) {
        self.total = total
        self.removable = removable
    }
}

extension Page {
    /// Names under Assets/ that this page needs.
    public var assetNames: Set<String> { Set(blocks.compactMap(\.asset) + [cover?.asset].compactMap { $0 }) }
}

/// Cleans up only on explicit request. Everything is checked again before each deletion.
extension FileWorkspaceStore {
    /// A file never counts as unused for this long: its page may still be on its way, for example from another Mac.
    static let assetGracePeriod: TimeInterval = 7 * 86_400
    /// Every backup from this period is kept; before that, the newest per page and day (UTC).
    static let fullBackupPeriod: TimeInterval = 86_400

    // MARK: Backups

    public func backupReport() throws -> BackupReport {
        guard let workspaceID else { throw WorkspaceError.notOpened }
        let root = backupRoot.appending(path: workspaceID.uuidString, directoryHint: .isDirectory)
        guard files.state(of: root) == .available else { return BackupReport(total: [], removable: []) }
        let cutoff = Self.timestamp(now().addingTimeInterval(-Self.fullBackupPeriod))
        var total: [StoredFile] = []
        var removable: [StoredFile] = []
        for folder in try files.list(root) where UUID(uuidString: folder) != nil {
            let directory = root.appending(path: folder, directoryHint: .isDirectory)
            let names = try files.list(directory).filter(Self.isBackupName).sorted()
            for (index, name) in names.enumerated() {
                let url = directory.appending(path: name)
                let file = StoredFile(url: url, size: try files.details(of: url).size)
                total.append(file)
                let hasLaterOnSameDay = index + 1 < names.count && names[index + 1].prefix(8) == name.prefix(8)
                if name < cutoff, hasLaterOnSameDay { removable.append(file) }
            }
        }
        return BackupReport(total: total, removable: removable)
    }

    public func removeBackups(_ confirmed: [StoredFile]) throws -> Int {
        let urls = Set(confirmed.map(\.url))
        let removable = try backupReport().removable.filter { urls.contains($0.url) }
        for file in removable { try files.removeFile(file.url) }
        return removable.count
    }

    /// Such as 20251221-120000000-1a2b3c4d.json, as created by backUp.
    private static func isBackupName(_ name: String) -> Bool {
        name.wholeMatch(of: /[0-9]{8}-[0-9]{9}-[0-9A-Fa-f]{8}\.json/) != nil
    }

    // MARK: Unused files

    public func unusedAssets(alsoUsed: Set<String>) throws -> [StoredFile] {
        let snapshot = try load()
        guard snapshot.problems.isEmpty, snapshot.unresolvedConflicts.isEmpty else { throw WorkspaceError.assetUseUnknown }
        try Self.refuseLink(assetsURL)
        guard files.state(of: assetsURL) == .available else { return [] }
        // On common volumes the case of names does not matter, so it does not matter here either.
        let used = Set(snapshot.pages.flatMap(\.page.assetNames).map { $0.lowercased() }).union(alsoUsed.map { $0.lowercased() })
        let cutoff = now().addingTimeInterval(-Self.assetGracePeriod)
        return try files.list(assetsURL).compactMap { name in
            // Folio names its files after a UUID. Everything else is not from Folio.
            guard UUID(uuidString: (name as NSString).deletingPathExtension) != nil, !used.contains(name.lowercased()) else { return nil }
            let url = assetsURL.appending(path: name)
            guard files.state(of: url) == .available else { return nil }
            let details = try files.details(of: url)
            guard let date = details.latestDate, date < cutoff else { return nil }
            return StoredFile(url: url, size: details.size)
        }
    }

    public func trashAssets(_ confirmed: [StoredFile], alsoUsed: Set<String>) throws -> Int {
        let urls = Set(confirmed.map(\.url))
        let unused = try unusedAssets(alsoUsed: alsoUsed).filter { urls.contains($0.url) }
        for file in unused { try files.coordinateWriting(at: file.url) { try files.trashFile($0) } }
        return unused.count
    }
}
