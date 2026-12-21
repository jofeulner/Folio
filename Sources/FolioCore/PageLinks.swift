import Foundation

/// Verweis auf eine Seite im Text: eine Link-Markierung mit eigener Adresse über dem zuletzt bekannten Titel.
public enum PageLink {
    private static let prefix = "folio:page/"

    public static func address(_ id: UUID) -> String { prefix + id.uuidString }

    public static func pageID(_ address: String) -> UUID? {
        address.hasPrefix(prefix) ? UUID(uuidString: String(address.dropFirst(prefix.count))) : nil
    }
}

extension TextMark {
    public var linkedPageID: UUID? { style == .link ? value.flatMap(PageLink.pageID) : nil }
}

extension RichText {
    /// Setzt aktuelle Titel ein. Ohne bekannten Titel bleibt der gespeicherte stehen.
    public func refreshingPageLinks(_ title: (UUID) -> String?) -> RichText {
        var result = self
        // Von hinten, damit die vorderen Positionen gültig bleiben.
        for mark in marks.reversed() {
            guard let id = mark.linkedPageID, let title = title(id), !title.isEmpty else { continue }
            let old = result.slice(mark.start..<mark.end)
            guard old.text != title else { continue }
            let length = (title as NSString).length
            // Formatierung, die den ganzen Verweis bedeckt, gilt auch für den neuen Titel.
            let marks = old.marks.filter { $0.length == old.length }.map {
                TextMark(start: 0, length: length, style: $0.style, value: $0.value)
            }
            result = result.slice(0..<mark.start) + RichText(title, marks: marks) + result.slice(mark.end..<result.length)
        }
        return result
    }
}

extension Page {
    /// Alle Seiten, auf die diese Seite verweist, im Text, als Seitenblock oder über eine Verknüpfung.
    public var linkTargets: Set<UUID> {
        var result: Set<UUID> = []
        for block in blocks {
            if let id = block.pageID { result.insert(id) }
            for mark in block.contents.flatMap(\.marks) { if let id = mark.linkedPageID { result.insert(id) } }
        }
        for case .relation(let ids) in values.values { result.formUnion(ids) }
        return result
    }
}

public enum Backlinks {
    /// Ziel zu verweisenden Seiten. Ohne Papierkorb, Selbstverweise und den Seitenblock der übergeordneten Seite.
    public static func index(_ pages: [Page]) -> [UUID: Set<UUID>] {
        let hidden = PageTree.trashedIDs(in: pages)
        let parents = Dictionary(pages.map { ($0.id, $0.parentID) }) { first, _ in first }
        var result: [UUID: Set<UUID>] = [:]
        for page in pages where !hidden.contains(page.id) {
            for target in page.linkTargets where target != page.id {
                if parents[target] == page.id, !page.mentions(target) { continue }
                result[target, default: []].insert(page.id)
            }
        }
        return result
    }

    /// Text des ersten Blocks, der die Seite erwähnt.
    public static func snippet(of target: UUID, in page: Page) -> String? {
        page.blocks.lazy.flatMap(\.contents).first { $0.marks.contains { $0.linkedPageID == target } }?.text
    }
}

private extension Page {
    /// Erwähnung im Text oder Verknüpfung, im Unterschied zum Seitenblock.
    func mentions(_ target: UUID) -> Bool {
        for case .relation(let ids) in values.values where ids.contains(target) { return true }
        return blocks.contains { $0.contents.contains { $0.marks.contains { $0.linkedPageID == target } } }
    }
}
