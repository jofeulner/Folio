import Foundation

public struct LoadedPage: Equatable, Sendable {
    public var page: Page
    public let fingerprint: Fingerprint

    public init(page: Page, fingerprint: Fingerprint) {
        self.page = page
        self.fingerprint = fingerprint
    }
}

/// A file that Folio shows but never changes.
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
    /// Pages for which the system keeps unresolved file versions.
    public var unresolvedConflicts: Set<UUID>
}

public enum SaveOutcome: Equatable, Sendable {
    case saved(LoadedPage)
    /// The draft exists as a page of its own. current is nil if the original is missing or unreadable.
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
    /// A symbolic link or special file in place of a regular file. It could point outside the workspace.
    case notARegularFile
    /// `Pages` or `Assets` is a symbolic link and could lead outside the workspace.
    case linkedFolder
    /// Folders and packages cannot be attached.
    case notAFile
    /// Not every page is readable. One of them could need a file that seems unused.
    case assetUseUnknown
}

public protocol WorkspaceStore: Sendable {
    /// Opens a workspace or initializes an empty folder.
    func open() async throws -> WorkspaceSnapshot
    func load() async throws -> WorkspaceSnapshot
    func create(_ page: Page) async throws -> LoadedPage
    func save(_ page: Page, basedOn fingerprint: Fingerprint) async throws -> SaveOutcome
    /// Saves a draft outside the workspace.
    func writeRescueCopy(of page: Page) async throws -> URL
    func requestDownload(fileName: String) async throws
    /// Removes a page file after a local backup, provided it is unchanged.
    func delete(_ id: UUID, basedOn fingerprint: Fingerprint) async throws
    /// Stores a file under Assets/ and returns its name.
    func addAsset(_ data: Data, fileExtension: String) async throws -> String
    /// Copies a file of any size to Assets/ and returns its name.
    func addAsset(copying source: URL) async throws -> String
    /// Copies a file from Assets/ to a free location outside.
    func copyAsset(_ name: String, to destination: URL) async throws
    /// Requests the download from iCloud if needed and fails with pageNotDownloaded until then.
    func assetData(_ name: String) async throws -> Data
    /// Earlier versions of a page that were backed up on this Mac, newest first.
    func versions(of id: UUID) async throws -> [PageVersion]
    func page(at version: PageVersion, of id: UUID) async throws -> Page
    /// Backups of this workspace and which of them are dropped when thinning.
    func backupReport() async throws -> BackupReport
    /// Permanently deletes what is still dispensable. Returns the number.
    func removeBackups(_ files: [StoredFile]) async throws -> Int
    /// Files under Assets/ that no page mentions. alsoUsed adds names from drafts.
    func unusedAssets(alsoUsed: Set<String>) async throws -> [StoredFile]
    /// Moves what is still unused to the system trash. Returns the number.
    func trashAssets(_ files: [StoredFile], alsoUsed: Set<String>) async throws -> Int
}
