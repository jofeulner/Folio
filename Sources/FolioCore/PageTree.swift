import Foundation

public struct PageNode: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let icon: String?
    public let isDatabase: Bool
    public let children: [PageNode]
}

public struct PageTree: Equatable, Sendable {
    public private(set) var roots: [PageNode] = []
    /// Pages whose parent is missing, including their subpages.
    public private(set) var orphans: [PageNode] = []
    /// Pages in or below a parent cycle, deliberately flat.
    public private(set) var cyclic: [PageNode] = []
    public private(set) var favorites: [PageNode] = []
    /// Templates with their subpages. Those of databases are only offered there.
    public private(set) var templates: [PageNode] = []

    public init() {}

    /// Pages in the trash and everything below them are left out.
    public init(pages all: [Page]) {
        let hidden = Self.trashedIDs(in: all)
        let pages = all.filter { !hidden.contains($0.id) }
        let known = Set(pages.map(\.id))
        let byParent = Dictionary(grouping: pages.filter { $0.parentID != nil }) { $0.parentID! }
        var reached: Set<UUID> = []

        let patterns = Self.templateIDs(in: pages)
        let regular = pages.filter { !patterns.contains($0.id) }

        // No cycle is reachable from roots and orphans: every page has exactly one parent.
        func node(_ page: Page) -> PageNode {
            reached.insert(page.id)
            // A template below a normal page is listed separately.
            let children = (byParent[page.id] ?? []).filter { patterns.contains(page.id) || !patterns.contains($0.id) }
                .sorted(by: Self.precedes).map(node)
            // Entries appear in the database itself, not in the sidebar.
            let isDatabase = page.database != nil
            return PageNode(
                id: page.id, title: page.title, icon: page.icon, isDatabase: isDatabase, children: isDatabase ? [] : children
            )
        }
        roots = regular.filter { $0.parentID == nil }.sorted(by: Self.precedes).map(node)
        orphans = regular.filter { page in page.parentID.map { !known.contains($0) } ?? false }
            .sorted(by: Self.precedes).map(node)
        let databases = Set(pages.filter { $0.database != nil }.map(\.id))
        // Those of databases are visited as well, otherwise they would count as cyclic.
        templates = pages.filter { page in page.isTemplate && page.parentID.map { !patterns.contains($0) } ?? true }
            .sorted(by: Self.precedes).map { (page: $0, node: node($0)) }
            .filter { $0.page.parentID.map { !databases.contains($0) } ?? true }.map(\.node)
        func flat(_ pages: [Page]) -> [PageNode] {
            pages.sorted(by: Self.precedes).map { PageNode(id: $0.id, title: $0.title, icon: $0.icon, isDatabase: $0.database != nil, children: []) }
        }
        cyclic = flat(pages.filter { !reached.contains($0.id) })
        favorites = flat(pages.filter(\.isFavorite))
    }

    /// Pages in the trash including all subpages.
    public static func trashedIDs(in pages: [Page]) -> Set<UUID> { idsBelow(pages) { $0.trashedAt != nil } }

    /// Templates including all subpages.
    public static func templateIDs(in pages: [Page]) -> Set<UUID> { idsBelow(pages, where: \.isTemplate) }

    /// Matching pages and everything below them.
    private static func idsBelow(_ pages: [Page], where matches: (Page) -> Bool) -> Set<UUID> {
        // Common case, for example without templates.
        guard pages.contains(where: matches) else { return [] }
        let byID = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
        return Set(pages.filter { page in
            var visited: Set<UUID> = []
            var current: Page? = page
            while let candidate = current, visited.insert(candidate.id).inserted {
                if matches(candidate) { return true }
                current = candidate.parentID.flatMap { byID[$0] }
            }
            return false
        }.map(\.id))
    }

    /// A page and everything below it, finite even with cycles.
    public static func subtreeIDs(of id: UUID, in pages: [Page]) -> Set<UUID> {
        let byParent = Dictionary(grouping: pages.filter { $0.parentID != nil }) { $0.parentID! }
        var result: Set<UUID> = []
        var pending = [id]
        while let next = pending.popLast() {
            guard result.insert(next).inserted else { continue }
            pending += (byParent[next] ?? []).map(\.id).filter { !result.contains($0) }
        }
        return result
    }

    public static func precedes(_ left: Page, _ right: Page) -> Bool {
        if left.position != right.position { return left.position < right.position }
        return switch left.title.localizedStandardCompare(right.title) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: left.id.uuidString < right.id.uuidString
        }
    }
}
