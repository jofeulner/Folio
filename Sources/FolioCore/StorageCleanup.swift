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
    /// Namen unter Assets/, die diese Seite braucht.
    public var assetNames: Set<String> { Set(blocks.compactMap(\.asset) + [cover?.asset].compactMap { $0 }) }
}

/// Aufräumen nur auf ausdrücklichen Wunsch. Vor jedem Löschen wird neu geprüft.
extension FileWorkspaceStore {
    /// So lange gilt eine Datei nie als ungenutzt: Ihre Seite kann noch unterwegs sein, etwa von einem anderen Mac.
    static let assetGracePeriod: TimeInterval = 7 * 86_400
    /// Aus diesem Zeitraum bleibt jede Sicherung, davor die neueste je Seite und Tag (UTC).
    static let fullBackupPeriod: TimeInterval = 86_400

    // MARK: Sicherungen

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

    /// Etwa 20251221-120000000-1a2b3c4d.json, wie backUp sie anlegt.
    private static func isBackupName(_ name: String) -> Bool {
        name.wholeMatch(of: /[0-9]{8}-[0-9]{9}-[0-9A-Fa-f]{8}\.json/) != nil
    }

    // MARK: Ungenutzte Dateien

    public func unusedAssets(alsoUsed: Set<String>) throws -> [StoredFile] {
        let snapshot = try load()
        guard snapshot.problems.isEmpty, snapshot.unresolvedConflicts.isEmpty else { throw WorkspaceError.assetUseUnknown }
        guard files.state(of: assetsURL) == .available else { return [] }
        // Auf üblichen Volumes ist die Schreibweise egal, also auch hier.
        let used = Set(snapshot.pages.flatMap(\.page.assetNames).map { $0.lowercased() }).union(alsoUsed.map { $0.lowercased() })
        let cutoff = now().addingTimeInterval(-Self.assetGracePeriod)
        return try files.list(assetsURL).compactMap { name in
            // Folio benennt seine Dateien nach einer UUID. Alles andere stammt nicht von Folio.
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
