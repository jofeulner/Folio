import Foundation

/// Nachschlagewerk über alle geladenen Seiten. Grundlage für Verknüpfungen, Gegenspalten und Auswertungen,
/// die deshalb nie in Dateien stehen müssen.
public struct PageIndex: Sendable {
    public static let empty = PageIndex([])

    private let pages: [UUID: Page]
    /// Verknüpfungsspalte, dann Zieleintrag, dann verknüpfende Einträge.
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

    /// Nur Seiten außerhalb des Papierkorbs.
    public func page(_ id: UUID) -> Page? { pages[id] }

    public func title(_ id: UUID) -> String { pages[id].map { $0.title.isEmpty ? untitled : $0.title } ?? "" }

    public func entries(of database: UUID) -> [Page] {
        pages.values.filter { $0.parentID == database }.sorted(by: PageTree.precedes)
    }

    /// Einträge aus `ids`, die es in der Datenbank gibt.
    func known(_ ids: [UUID], in database: UUID?) -> [UUID] {
        var seen: Set<UUID> = []
        return ids.filter { pages[$0] != nil && pages[$0]?.parentID == database && seen.insert($0).inserted }
    }

    func linking(to id: UUID, by property: DatabaseProperty) -> [UUID] {
        guard let relation = property.relationID, let database = property.databaseID,
              pages[database]?.database?.property(relation)?.kind == .relation else { return [] }
        return known(sources[relation]?[id] ?? [], in: database).compactMap(page).sorted(by: PageTree.precedes).map(\.id)
    }
}

public enum RollupFunction: String, Codable, Sendable, CaseIterable {
    case count, sum, average, min, max

    /// nil, wenn es nichts zu rechnen gibt.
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

    /// Rechnet nur über gespeicherte Zahlen, nie über andere Auswertungen. Ein Kreis kann so nicht entstehen.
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
