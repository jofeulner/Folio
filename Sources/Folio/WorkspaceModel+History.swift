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
        let (database, values) = entryValues(for: version.database, of: history.pageID)
        grouped {
            mutate(history.pageID) {
                $0.title = version.title
                $0.icon = version.icon
                $0.cover = version.cover
                $0.blocks = version.blocks
                $0.database = database
                $0.values = version.values
            }
            for value in values { setValue(value.value, of: value.property, in: value.entry) }
        }
        await flush(history.pageID)
    }

    /// Entries are not part of the version. If a column had another type then, their values are converted to it,
    /// otherwise the column would look empty.
    private func entryValues(
        for version: Database?, of id: UUID
    ) -> (database: Database?, values: [(entry: UUID, property: UUID, value: PropertyValue)]) {
        guard var restored = version, let current = page(id)?.database else { return (version, []) }
        let all = entries(of: id) + templates(of: id)
        var values: [(entry: UUID, property: UUID, value: PropertyValue)] = []
        for index in restored.properties.indices {
            let old = restored.properties[index]
            guard let position = current.properties.firstIndex(where: { $0.id == old.id }), current.properties[position].kind != old.kind else { continue }
            var source = current
            // Known options keep their IDs and colors.
            let known = old.options ?? []
            source.properties[position].options = known + (source.properties[position].options ?? []).filter { option in !known.contains { $0.id == option.id } }
            let conversion = source.converting(old.id, to: old.kind, entries: all)
            guard !conversion.values.isEmpty else { continue }
            restored.properties[index].options = conversion.database.property(old.id)?.options
            values += conversion.values.map { (entry: $0.key, property: old.id, value: $0.value) }
        }
        return (restored, values)
    }
}
