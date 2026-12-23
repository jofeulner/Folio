import FolioCore

struct StorageOverview: Equatable {
    let backups: BackupReport
    /// nil if an unreadable page or a conflict prevents the check.
    let unusedAssets: [StoredFile]?
}

enum StoragePhase: Equatable {
    case working
    case ready(StorageOverview)
}

extension WorkspaceModel {
    /// Names that only exist in memory: drafts, undo steps and the pasteboard.
    private var assetNamesInMemory: Set<String> {
        var names = Set(pagesInMemory.flatMap(\.assetNames))
        names.formUnion(BlockClipboard.read()?.blocks.compactMap(\.asset) ?? [])
        return names
    }

    func measureStorage() async { await updateStorage { _ in } }

    /// Deletes only what the overview last showed as dispensable.
    func thinBackups() async {
        guard case .ready(let overview) = storagePhase else { return }
        await updateStorage { _ = try await $0.removeBackups(overview.backups.removable) }
    }

    func trashUnusedAssets() async {
        guard case .ready(let overview) = storagePhase, let unused = overview.unusedAssets else { return }
        let names = assetNamesInMemory
        await updateStorage { _ = try await $0.trashAssets(unused, alsoUsed: names) }
    }

    func closeStorage() { storagePhase = nil }

    /// Performs the action and then measures again, even if it succeeded only partly.
    private func updateStorage(_ action: (any WorkspaceStore) async throws -> Void) async {
        guard let store, phase == .ready, storagePhase != .working else { return }
        storagePhase = .working
        var failure: String?
        do { try await action(store) } catch { failure = describe(error) }
        var result: StorageOverview?
        do {
            let backups = try await store.backupReport()
            var unused: [StoredFile]?
            do {
                unused = try await store.unusedAssets(alsoUsed: assetNamesInMemory)
            } catch WorkspaceError.assetUseUnknown {}
            result = StorageOverview(backups: backups, unusedAssets: unused)
        } catch {
            failure = failure ?? describe(error)
        }
        // Closed in the meantime, or another workspace was opened.
        if storagePhase == .working { storagePhase = result.map(StoragePhase.ready) }
        if let failure { storagePhase = nil; errorMessage = failure }
    }
}
