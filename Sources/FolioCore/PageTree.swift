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
    /// Seiten, deren Elternseite fehlt, samt ihren Unterseiten.
    public private(set) var orphans: [PageNode] = []
    /// Seiten in oder unter einem Elternzyklus, bewusst flach.
    public private(set) var cyclic: [PageNode] = []
    public private(set) var favorites: [PageNode] = []

    public init() {}

    /// Seiten im Papierkorb und alles darunter bleiben außen vor.
    public init(pages all: [Page]) {
        let hidden = Self.trashedIDs(in: all)
        let pages = all.filter { !hidden.contains($0.id) }
        let known = Set(pages.map(\.id))
        let byParent = Dictionary(grouping: pages.filter { $0.parentID != nil }) { $0.parentID! }
        var reached: Set<UUID> = []

        // Von Wurzeln und Waisen aus ist kein Zyklus erreichbar: Jede Seite hat genau eine Elternseite.
        func node(_ page: Page) -> PageNode {
            reached.insert(page.id)
            let children = (byParent[page.id] ?? []).sorted(by: Self.precedes).map(node)
            // Einträge stehen in der Datenbank selbst, nicht in der Seitenleiste.
            let isDatabase = page.database != nil
            return PageNode(
                id: page.id, title: page.title, icon: page.icon, isDatabase: isDatabase, children: isDatabase ? [] : children
            )
        }
        roots = pages.filter { $0.parentID == nil }.sorted(by: Self.precedes).map(node)
        orphans = pages.filter { page in page.parentID.map { !known.contains($0) } ?? false }
            .sorted(by: Self.precedes).map(node)
        func flat(_ pages: [Page]) -> [PageNode] {
            pages.sorted(by: Self.precedes).map { PageNode(id: $0.id, title: $0.title, icon: $0.icon, isDatabase: $0.database != nil, children: []) }
        }
        cyclic = flat(pages.filter { !reached.contains($0.id) })
        favorites = flat(pages.filter(\.isFavorite))
    }

    /// Seiten im Papierkorb samt allen Unterseiten.
    public static func trashedIDs(in pages: [Page]) -> Set<UUID> {
        let byID = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
        return Set(pages.filter { page in
            var visited: Set<UUID> = []
            var current: Page? = page
            while let candidate = current, visited.insert(candidate.id).inserted {
                if candidate.trashedAt != nil { return true }
                current = candidate.parentID.flatMap { byID[$0] }
            }
            return false
        }.map(\.id))
    }

    /// Eine Seite und alles darunter, auch bei Zyklen endlich.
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
