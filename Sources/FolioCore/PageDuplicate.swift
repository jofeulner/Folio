import Foundation

extension Page {
    /// Copies of a page and everything below it, parents before their children. Subpages in the trash are left out.
    /// Links, relations and database references within the copied part lead to the copies, all others stay.
    /// Images and files are shared with the original.
    public static func duplicates(of id: UUID, title: String, in pages: [Page]) -> [Page] {
        let hidden = PageTree.trashedIDs(in: pages)
        let ids = PageTree.subtreeIDs(of: id, in: pages).subtracting(hidden)
        let byID = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
        // Within a parent cycle there is no place for a copy.
        guard ids.contains(id), let original = byID[id], original.parentID.map({ !ids.contains($0) }) ?? true else { return [] }
        let copies = Dictionary(uniqueKeysWithValues: ids.map { ($0, UUID()) })

        func copy(_ page: Page) -> Page {
            var copy = page
            copy.id = copies[page.id] ?? UUID()
            copy.revision = UUID()
            copy.isFavorite = false
            copy.blocks = page.blocks.map { $0.withNewIDs().redirectingPages(copies) }
            copy.values = page.values.mapValues { $0.redirectingPages(copies) }
            copy.database?.redirectPages(copies)
            return copy
        }
        var top = copy(original)
        top.title = title
        // An interrupted copy must not leave pages without a parent.
        let children = Dictionary(grouping: ids.subtracting([id]).compactMap { byID[$0] }) { $0.parentID }
        var ordered: [Page] = [], level = [id]
        while !level.isEmpty {
            let next = level.flatMap { children[$0] ?? [] }
            ordered += next
            level = next.map(\.id)
        }
        let below = ordered.map { page in
            var child = copy(page)
            child.parentID = page.parentID.flatMap { copies[$0] }
            return child
        }
        return [top] + below
    }
}

private extension Block {
    func redirectingPages(_ copies: [UUID: UUID]) -> Block {
        var result = self
        result.pageID = pageID.map { copies[$0] ?? $0 }
        result.content = content.redirectingPages(copies)
        for cell in table?.cells ?? [] { result.table?[cell.id] = cell.content.redirectingPages(copies) }
        return result
    }
}

private extension RichText {
    func redirectingPages(_ copies: [UUID: UUID]) -> RichText {
        guard marks.contains(where: { $0.linkedPageID.map { copies[$0] != nil } ?? false }) else { return self }
        return RichText(text, marks: marks.map { mark in
            var mark = mark
            if let copy = mark.linkedPageID.flatMap({ copies[$0] }) { mark.value = PageLink.address(copy) }
            return mark
        })
    }
}

private extension PropertyValue {
    func redirectingPages(_ copies: [UUID: UUID]) -> PropertyValue {
        switch self {
        case .relation(let ids): .relation(ids.map { copies[$0] ?? $0 })
        // Filters store the entry of a relation this way. Option IDs are never page IDs.
        case .select(let id): .select(copies[id] ?? id)
        default: self
        }
    }
}

private extension Database {
    /// Properties and views keep their IDs, since values and reverse properties refer to them.
    mutating func redirectPages(_ copies: [UUID: UUID]) {
        for index in properties.indices { properties[index].databaseID = properties[index].databaseID.map { copies[$0] ?? $0 } }
        for view in views.indices {
            views[view].filters = views[view].filters?.map { filter in
                var filter = filter
                filter.value = filter.value?.redirectingPages(copies)
                return filter
            }
        }
    }
}
