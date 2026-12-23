import Foundation

/// Lookup across all loaded pages. Basis for relations, reverse properties and rollups,
/// which therefore never have to be stored in files.
public struct PageIndex: Sendable {
    public static let empty = PageIndex([])

    private let pages: [UUID: Page]
    /// Relation property, then target entry, then linking entries.
    private let sources: [UUID: [UUID: [UUID]]]
    private let untitled: String

    public init(_ all: [Page], untitled: String = "Ohne Titel") {
        let hidden = PageTree.trashedIDs(in: all)
        let visible = all.filter { !hidden.contains($0.id) }
        var sources: [UUID: [UUID: [UUID]]] = [:]
        for page in visible {
            for (property, value) in page.values {
                guard case .relation(let ids) = value else { continue }
                for id in ids { sources[property, default: [:]][id, default: []].append(page.id) }
            }
        }
        pages = Dictionary(visible.map { ($0.id, $0) }) { first, _ in first }
        self.sources = sources
        self.untitled = untitled
    }

    /// Only pages outside the trash.
    public func page(_ id: UUID) -> Page? { pages[id] }

    public func title(_ id: UUID) -> String { pages[id].map { $0.title.isEmpty ? untitled : $0.title } ?? "" }

    public func entries(of database: UUID) -> [Page] {
        pages.values.filter { $0.parentID == database && !$0.isTemplate }.sorted(by: PageTree.precedes)
    }

    /// Entries from `ids` that exist in the database.
    func known(_ ids: [UUID], in database: UUID?) -> [UUID] {
        var seen: Set<UUID> = []
        return ids.filter { id in
            guard let page = pages[id] else { return false }
            return page.parentID == database && !page.isTemplate && seen.insert(id).inserted
        }
    }

    func linking(to id: UUID, by property: DatabaseProperty) -> [UUID] {
        guard let relation = property.relationID, let database = property.databaseID,
              pages[database]?.database?.property(relation)?.kind == .relation else { return [] }
        return known(sources[relation]?[id] ?? [], in: database).compactMap(page).sorted(by: PageTree.precedes).map(\.id)
    }
}

public enum RollupFunction: String, Codable, Sendable, CaseIterable {
    case count, sum, average, min, max

    /// nil if there is nothing to calculate.
    func apply(_ numbers: [Double]) -> Double? {
        guard !numbers.isEmpty else { return nil }
        let result: Double? = switch self {
        case .count: Double(numbers.count)
        case .sum: numbers.reduce(0, +)
        case .average: numbers.reduce(0, +) / Double(numbers.count)
        case .min: numbers.min()
        case .max: numbers.max()
        }
        return result.flatMap { $0.isFinite ? $0 : nil }
    }
}

extension Database {
    func linkedIDs(_ property: DatabaseProperty, _ page: Page, _ index: PageIndex) -> [UUID] {
        switch property.kind {
        case .relation:
            guard case .relation(let ids) = page.values[property.id] else { return [] }
            return index.known(ids, in: property.databaseID)
        case .reverse: return index.linking(to: page.id, by: property)
        default: return []
        }
    }

    /// Calculates only over stored numbers, never over other rollups. That way no cycle can arise.
    func rollup(_ property: DatabaseProperty, _ page: Page, _ index: PageIndex) -> Double? {
        guard let relation = property.relationID.flatMap(self.property), let function = property.function,
              relation.kind == .relation || relation.kind == .reverse else { return nil }
        let ids = linkedIDs(relation, page, index)
        if function == .count { return Double(ids.count) }
        guard let column = property.columnID,
              relation.databaseID.flatMap(index.page)?.database?.property(column)?.kind == .number else { return nil }
        return function.apply(ids.compactMap {
            if case .number(let number) = index.page($0)?.values[column] { return number }
            return nil
        })
    }
}
