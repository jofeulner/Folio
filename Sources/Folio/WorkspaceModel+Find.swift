import FolioCore
import Foundation

/// Search within the open page.
struct PageFind: Equatable {
    /// Request to bring a match into view, valid once.
    struct Reveal: Equatable {
        let match: TextMatch
        let serial: Int
    }

    var query = ""
    /// Increases when the search field should receive focus again.
    var focusSerial = 0
    var selection = 0
    var reveal: Reveal?
    private(set) var matches: [TextMatch] = []
    private var fields: [UUID: [Range<Int>]] = [:]

    var current: TextMatch? { matches.indices.contains(selection) ? matches[selection] : nil }

    mutating func setMatches(_ new: [TextMatch]) {
        matches = new
        fields = Dictionary(grouping: new, by: \.fieldID).mapValues { $0.map(\.range) }
        selection = min(selection, max(new.count - 1, 0))
    }

    func highlight(in fieldID: UUID) -> FindHighlight? {
        guard let ranges = fields[fieldID] else { return nil }
        return FindHighlight(
            ranges: ranges, current: current.flatMap { $0.fieldID == fieldID ? $0.range : nil },
            reveal: reveal.flatMap { $0.match.fieldID == fieldID ? $0 : nil }
        )
    }
}

/// Matches within one text view.
struct FindHighlight: Equatable {
    let ranges: [Range<Int>]
    let current: Range<Int>?
    let reveal: PageFind.Reveal?
}

extension WorkspaceModel {
    /// Databases have filters instead.
    var canFindOnPage: Bool { selectedPageID.flatMap(page).map { $0.database == nil } ?? false }

    func showFind() {
        guard canFindOnPage else { return }
        if pageFind == nil { pageFind = PageFind() }
        pageFind?.focusSerial += 1
    }

    func find(_ query: String) {
        guard var find = pageFind, find.query != query, let page = selectedPageID.flatMap(page) else { return }
        find.query = query
        find.selection = 0
        find.setMatches(page.matches(for: query))
        // Typing should not open toggles as long as something visible matches.
        let visible = Set(page.visibleBlocks.flatMap { block in block.table.map { $0.cells.map(\.id) } ?? [block.id] })
        find.selection = find.matches.firstIndex { visible.contains($0.fieldID) } ?? 0
        pageFind = find
        revealMatch()
    }

    /// Continues at the other end after the last match.
    func moveFind(by step: Int) {
        guard let find = pageFind, !find.matches.isEmpty else { return }
        pageFind?.selection = (find.selection + step + find.matches.count) % find.matches.count
        revealMatch()
    }

    /// The text changed while the search is open.
    func refreshFind() {
        guard var find = pageFind, let page = selectedPageID.flatMap(page) else { return }
        find.setMatches(page.matches(for: find.query))
        if find != pageFind { pageFind = find }
    }

    /// Writing continues at the current match.
    func closeFind() {
        let match = pageFind?.current
        pageFind = nil
        if let match, let id = selectedPageID { focusBlock(match.fieldID, of: id, at: match.range.upperBound) }
    }

    private func revealMatch() {
        guard let match = pageFind?.current, let id = selectedPageID, let page = page(id), let row = root(of: match.fieldID, in: page) else {
            pageFind?.reveal = nil
            return
        }
        for toggle in page.collapsedToggles(hiding: row) { toggleCollapsed(toggle, of: id) }
        findSerial += 1
        pageFind?.reveal = PageFind.Reveal(match: match, serial: findSerial)
    }

    func findRevealed(_ serial: Int) {
        if pageFind?.reveal?.serial == serial { pageFind?.reveal = nil }
    }
}
