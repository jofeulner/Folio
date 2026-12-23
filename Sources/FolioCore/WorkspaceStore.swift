import Foundation

public struct LoadedPage: Equatable, Sendable {
    public var page: Page
    public let fingerprint: Fingerprint

    public init(page: Page, fingerprint: Fingerprint) {
        self.page = page
        self.fingerprint = fingerprint
    }
}

/// Eine Datei, die Folio anzeigt, aber nie verändert.
public struct PageProblem: Identifiable, Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case format(PageFormatError)
        case notDownloaded
        case unexpectedFile
        case unreadable(String)
    }

    public var id: String { fileName }
    public let fileName: String
    public let reason: Reason
}

public struct WorkspaceSnapshot: Equatable, Sendable {
    public var workspaceID: UUID
    public var pages: [LoadedPage]
    public var problems: [PageProblem]
    /// Seiten, für die das System ungelöste Dateiversionen führt.
    public var unresolvedConflicts: Set<UUID>
}

public enum SaveOutcome: Equatable, Sendable {
    case saved(LoadedPage)
    /// Der Entwurf liegt als eigene Seite vor. current ist nil, wenn das Original fehlt oder unlesbar ist.
    case conflict(copy: LoadedPage, current: LoadedPage?)
}

public enum WorkspaceError: Error, Equatable, Sendable {
    case notAWorkspace
    case workspaceNotDownloaded
    case pagesFolderMissing
    case manifestUnreadable(PageFormatError)
    case pageNotDownloaded
    case notOpened
    case fileExists
    case changedExternally
    case invalidAssetName
    case assetMissing
    /// Ordner und Pakete lassen sich nicht anhängen.
    case notAFile
    /// Nicht jede Seite ist lesbar. Eine davon könnte eine scheinbar ungenutzte Datei brauchen.
    case assetUseUnknown
}

public protocol WorkspaceStore: Sendable {
    /// Öffnet einen Workspace oder initialisiert einen leeren Ordner.
    func open() async throws -> WorkspaceSnapshot
    func load() async throws -> WorkspaceSnapshot
    func create(_ page: Page) async throws -> LoadedPage
    func save(_ page: Page, basedOn fingerprint: Fingerprint) async throws -> SaveOutcome
    /// Sichert einen Entwurf außerhalb des Workspace.
    func writeRescueCopy(of page: Page) async throws -> URL
    func requestDownload(fileName: String) async throws
    /// Entfernt eine Seitendatei nach einer lokalen Sicherung, sofern sie unverändert ist.
    func delete(_ id: UUID, basedOn fingerprint: Fingerprint) async throws
    /// Legt eine Datei unter Assets/ ab und liefert ihren Namen.
    func addAsset(_ data: Data, fileExtension: String) async throws -> String
    /// Kopiert eine Datei beliebiger Größe nach Assets/ und liefert ihren Namen.
    func addAsset(copying source: URL) async throws -> String
    /// Kopiert eine Datei aus Assets/ an einen freien Ort außerhalb.
    func copyAsset(_ name: String, to destination: URL) async throws
    /// Fordert bei Bedarf den Download aus iCloud an und scheitert bis dahin mit pageNotDownloaded.
    func assetData(_ name: String) async throws -> Data
    /// Sicherungen dieses Workspace und welche davon beim Ausdünnen entfallen.
    func backupReport() async throws -> BackupReport
    /// Löscht endgültig, was davon weiterhin entbehrlich ist. Liefert die Anzahl.
    func removeBackups(_ files: [StoredFile]) async throws -> Int
    /// Dateien unter Assets/, die keine Seite nennt. alsoUsed ergänzt Namen aus Entwürfen.
    func unusedAssets(alsoUsed: Set<String>) async throws -> [StoredFile]
    /// Legt in den Papierkorb des Systems, was davon weiterhin ungenutzt ist. Liefert die Anzahl.
    func trashAssets(_ files: [StoredFile], alsoUsed: Set<String>) async throws -> Int
}
