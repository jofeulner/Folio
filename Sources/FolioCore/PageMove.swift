import Foundation

extension PageTree {
    public enum Placement: Equatable, Sendable {
        case before(UUID)
        case after(UUID)
        case lastChild(of: UUID?)
    }

    public struct Move: Equatable, Sendable {
        public let parentID: UUID?
        /// Neue Positionen. Meist nur die verschobene Seite, damit wenige Dateien geschrieben werden.
        public let positions: [UUID: Double]
    }

    /// Liefert nil, wenn das Ziel fehlt oder in der verschobenen Seite selbst liegt.
    public static func move(_ id: UUID, _ placement: Placement, in pages: [Page]) -> Move? {
        let parentID: UUID?
        switch placement {
        case .before(let target), .after(let target):
            guard target != id, let page = pages.first(where: { $0.id == target }) else { return nil }
            parentID = page.parentID
        case .lastChild(let parent):
            parentID = parent
        }
        if let parentID, subtreeIDs(of: id, in: pages).contains(parentID) { return nil }

        let siblings = pages
            .filter { $0.parentID == parentID && $0.id != id && $0.trashedAt == nil }
            .sorted(by: precedes)
        let index: Int
        switch placement {
        case .before(let target):
            guard let found = siblings.firstIndex(where: { $0.id == target }) else { return nil }
            index = found
        case .after(let target):
            guard let found = siblings.firstIndex(where: { $0.id == target }) else { return nil }
            index = found + 1
        case .lastChild:
            index = siblings.count
        }
        let lower = index > 0 ? siblings[index - 1].position : nil
        let upper = index < siblings.count ? siblings[index].position : nil
        let candidate: Double = switch (lower, upper) {
        case (nil, nil): 0
        case (nil, let upper?): upper - 1
        case (let lower?, nil): lower + 1
        case (let lower?, let upper?): lower + (upper - lower) / 2
        }
        if candidate.isFinite, lower.map({ $0 < candidate }) ?? true, upper.map({ candidate < $0 }) ?? true {
            return Move(parentID: parentID, positions: [id: candidate])
        }
        // Kein Platz dazwischen, etwa weil alle Seiten aus Version 1 auf 0 stehen.
        var order = siblings.map(\.id)
        order.insert(id, at: index)
        return Move(parentID: parentID, positions: Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, Double($0 + 1)) }))
    }
}
