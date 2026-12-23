import FolioCore
import Foundation

/// Earlier versions of a page while the dialog is open.
struct VersionHistory: Equatable {
    let pageID: UUID
    let versions: [PageVersion]
    var selected: PageVersion?
    /// Content of the selected version, nil while it is being read.
    var preview: Page?
    var failure: String?
}

extension WorkspaceModel {
    func showVersions(of id: UUID) async {
        guard let store, phase == .ready, versionHistory == nil else { return }
        commitCell()
        // The current state must be on disk before an older one can replace it.
        guard await flush(id), page(id) != nil else { return }
        let workspace = workspaceID
        do {
            let versions = try await store.versions(of: id)
            guard workspace == workspaceID, page(id) != nil else { return }
            select(id)
            versionHistory = VersionHistory(pageID: id, versions: versions)
            await selectVersion(versions.first)
        } catch {
            errorMessage = describe(error)
        }
    }

    func selectVersion(_ version: PageVersion?) async {
        guard let store, let id = versionHistory?.pageID else { return }
        versionHistory?.selected = version
        versionHistory?.preview = nil
        versionHistory?.failure = nil
        guard let version else { return }
        let result: Result<Page, any Error>
        do { result = .success(try await store.page(at: version, of: id)) } catch { result = .failure(error) }
        // Another version was chosen or the dialog was closed in the meantime.
        guard versionHistory?.pageID == id, versionHistory?.selected == version else { return }
        switch result {
        case .success(let page): versionHistory?.preview = page
        case .failure(let error): versionHistory?.failure = describe(error)
        }
    }

    /// Replaces the content as one undo step. Saving backs up the current state first, so nothing is lost.
    func restoreSelectedVersion() async {
        guard let history = versionHistory, let version = history.preview else { return }
        versionHistory = nil
        guard page(history.pageID) != nil else { return }
        blockSelection = nil
        mutate(history.pageID) {
            $0.title = version.title
            $0.icon = version.icon
            $0.cover = version.cover
            $0.blocks = version.blocks
            $0.database = version.database
            $0.values = version.values
        }
        await flush(history.pageID)
    }
}
