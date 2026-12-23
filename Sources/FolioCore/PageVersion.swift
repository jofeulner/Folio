import Foundation

/// Earlier state of a page, stored as a local backup before it was overwritten.
public struct PageVersion: Identifiable, Hashable, Sendable {
    /// File name of the backup.
    public let id: String
    /// When a newer state replaced this one.
    public let date: Date

    public init?(fileName: String) {
        guard FileWorkspaceStore.isBackupName(fileName) else { return nil }
        let digits = fileName.compactMap(\.wholeNumberValue).map { $0 }
        func number(_ range: Range<Int>) -> Int { digits[range].reduce(0) { $0 * 10 + $1 } }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = DateComponents(
            calendar: calendar, year: number(0..<4), month: number(4..<6), day: number(6..<8),
            hour: number(8..<10), minute: number(10..<12), second: number(12..<14)
        )
        guard parts.isValidDate, let date = calendar.date(from: parts) else { return nil }
        id = fileName
        self.date = date.addingTimeInterval(Double(number(14..<17)) / 1000)
    }

    /// The newest version of every period. Folio saves after every short pause, so neighbors hardly differ.
    public static func condensed(_ versions: [PageVersion], minutes: Int = 10) -> [PageVersion] {
        var seen: Set<Int> = []
        return versions.sorted { $0.id > $1.id }.filter { seen.insert(Int($0.date.timeIntervalSince1970) / (minutes * 60)).inserted }
    }
}

extension FileWorkspaceStore {
    public func versions(of id: UUID) throws -> [PageVersion] {
        let directory = try backupDirectory(of: id)
        guard files.state(of: directory) == .available else { return [] }
        // Names start with the time, so their order is also the order in time.
        return try files.list(directory).compactMap(PageVersion.init(fileName:)).sorted { $0.id > $1.id }
    }

    public func page(at version: PageVersion, of id: UUID) throws -> Page {
        let url = try backupDirectory(of: id).appending(path: version.id)
        let page = try PageCodec.decode(files.coordinateReading(at: url) { try files.read($0) })
        guard page.id == id else { throw PageFormatError.identifierMismatch }
        return page
    }

    private func backupDirectory(of id: UUID) throws -> URL {
        guard let workspaceID else { throw WorkspaceError.notOpened }
        return backupRoot.appending(path: "\(workspaceID.uuidString)/\(id.uuidString)", directoryHint: .isDirectory)
    }
}
