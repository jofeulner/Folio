import Foundation

public struct SearchHit: Identifiable, Hashable, Sendable {
    public var id: UUID { pageID }
    public let pageID: UUID
    public let title: String
    /// Text des ersten passenden Blocks, nil bei einem reinen Titeltreffer.
    public let snippet: String?
}

public enum PageSearch {
    /// Höchstens ein Treffer je Seite, Titeltreffer zuerst.
    public static func hits(for query: String, in pages: [Page]) -> [SearchHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        func matches(_ text: String) -> Bool { text.range(of: needle, options: .caseInsensitive) != nil }

        let hidden = PageTree.trashedIDs(in: pages)
        var titleHits: [SearchHit] = [], blockHits: [SearchHit] = []
        for page in pages.filter({ !hidden.contains($0.id) }).sorted(by: { ($0.title, $0.id.uuidString) < ($1.title, $1.id.uuidString) }) {
            let texts = page.values.values.compactMap { value -> String? in
                switch value {
                case .text(let text), .url(let text): text
                default: nil
                }
            }
            let snippet = page.blocks.lazy.flatMap(\.contents).first { matches($0.text) }?.text ?? texts.filter(matches).min()
            let hit = SearchHit(pageID: page.id, title: page.title, snippet: snippet)
            if matches(page.title) { titleHits.append(hit) } else if snippet != nil { blockHits.append(hit) }
        }
        return titleHits + blockHits
    }
}
