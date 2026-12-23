import FolioCore
import Foundation

extension WorkspaceModel {
    /// Patterns for entries of a database.
    func templates(of database: UUID) -> [Page] {
        drafts.filter { $0.parentID == database && $0.isTemplate && $0.trashedAt == nil }.sorted(by: PageTree.precedes)
    }

    /// The page itself becomes the template and moves to the templates, or back to its place in the tree.
    func setTemplate(_ isTemplate: Bool, _ id: UUID) { mutate(id, .untracked) { $0.isTemplate = isTemplate } }

    func createTemplate(in database: UUID) async {
        guard page(database)?.database != nil else { return }
        commitCell()
        let new = await addPage(parentID: database) {
            $0.isTemplate = true
            $0.title = L("Neue Vorlage")
        }
        guard let new, selectedPageID == database else { return }
        select(new)
        focusTitle(of: new)
    }
}
