import FolioCore

struct StorageOverview: Equatable {
    let backups: BackupReport
    /// nil, wenn eine unlesbare Seite oder ein Konflikt die Prüfung verhindert.
    let unusedAssets: [StoredFile]?
}

enum StoragePhase: Equatable {
    case working
    case ready(StorageOverview)
}

extension WorkspaceModel {
    /// Namen, die nur im Speicher vorkommen: Entwürfe, Widerrufen-Schritte und die Zwischenablage.
    private var assetNamesInMemory: Set<String> {
        var names = Set(pagesInMemory.flatMap(\.assetNames))
        names.formUnion(BlockClipboard.read()?.blocks.compactMap(\.asset) ?? [])
        return names
    }

    func measureStorage() async { await updateStorage { _ in } }

    /// Löscht nur, was die Übersicht zuletzt als entbehrlich gezeigt hat.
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

    /// Führt die Aktion aus und misst danach neu, auch wenn sie nur teilweise gelang.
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
        // Inzwischen geschlossen oder ein anderer Workspace geöffnet.
        if storagePhase == .working { storagePhase = result.map(StoragePhase.ready) }
        if let failure { storagePhase = nil; errorMessage = failure }
    }
}
