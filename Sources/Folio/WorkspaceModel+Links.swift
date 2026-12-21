import FolioCore
import Foundation

/// Stelle der Schreibmarke und ihre Lage im Textfeld.
struct TextCaret: Equatable {
    let utf16Offset: Int
    let rect: CGRect
}

enum MentionOption: Hashable {
    case page(UUID)
    case create(String)
}

/// Seitensuche an der Schreibmarke, geöffnet durch @ oder [[.
struct MentionMenu: Equatable {
    let blockID: UUID
    let trigger: String
    /// Beginn des Auslösers in UTF-16-Einheiten.
    let start: Int
    var query = ""
    var rect: CGRect
    var options: [MentionOption]
    var selection = 0

    var typed: String { trigger + query }
    var range: Range<Int> { start..<(start + (typed as NSString).length) }
}

extension WorkspaceModel {
    /// Text eines Verweises: Emoji und Titel.
    func linkText(for id: UUID) -> String? {
        page(id).map { ($0.icon.map { $0 + " " } ?? "") + displayTitle($0.title) }
    }

    func openLinkedPage(_ id: UUID) {
        if page(id) != nil {
            select(id)
        } else {
            errorMessage = L("Diese Seite ist nicht vorhanden oder noch nicht synchronisiert. Der Verweis bleibt erhalten.")
        }
    }

    // MARK: Auswahl

    func updateMentionMenu(in block: Block, old: RichText, caret: TextCaret, of id: UUID) {
        let text = block.text as NSString
        let head = text.substring(to: min(caret.utf16Offset, text.length)) as NSString
        if var menu = mentionMenu, menu.blockID == block.id {
            mentionMenu = nil
            guard block.kind != .code, head.length >= menu.start + menu.trigger.utf16.count,
                  head.substring(from: menu.start).hasPrefix(menu.trigger) else { return }
            menu.query = String(head.substring(from: menu.start).dropFirst(menu.trigger.count))
            guard menu.query.first?.isWhitespace != true, !menu.query.contains("\n"), menu.query.count <= 60 else { return }
            menu.options = mentionOptions(for: menu.query, on: id)
            menu.rect = caret.rect
            menu.selection = 0
            mentionMenu = menu
        } else if block.kind != .code, block.content.length > old.length {
            for trigger in ["@", "[["] where head.hasSuffix(trigger) {
                let start = head.length - trigger.utf16.count
                // Kein Menü in Mailadressen.
                if trigger == "@", let previous = head.substring(to: start).last, previous.isLetter || previous.isNumber { continue }
                // Ohne andere Seiten ist die Liste leer, bis ein Name zum Anlegen getippt ist.
                mentionMenu = MentionMenu(
                    blockID: block.id, trigger: trigger, start: start, rect: caret.rect, options: mentionOptions(for: "", on: id)
                )
            }
        }
    }

    private func mentionOptions(for query: String, on id: UUID) -> [MentionOption] {
        let needle = query.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "]")))
        func rank(_ title: String) -> Int? {
            guard !needle.isEmpty else { return title.isEmpty ? 1 : 0 }
            guard let range = title.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) else { return nil }
            return range.lowerBound == title.startIndex ? 0 : 1
        }
        let hits = drafts.filter { $0.id != id && !isInTrash($0.id) }.compactMap { page in rank(page.title).map { (page, $0) } }
            .sorted { left, right in
                if left.1 != right.1 { return left.1 < right.1 }
                let order = left.0.title.localizedStandardCompare(right.0.title)
                return order == .orderedSame ? left.0.id.uuidString < right.0.id.uuidString : order == .orderedAscending
            }
        return hits.prefix(7).map { .page($0.0.id) } + (needle.isEmpty ? [] : [.create(needle)])
    }

    func chooseMention(_ option: MentionOption, of id: UUID) async {
        guard let menu = mentionMenu else { return }
        mentionMenu = nil
        switch option {
        case .page(let target):
            insertMention(of: target, for: menu, in: id)
        case .create(let title):
            if let target = await addPage(parentID: id, configure: { $0.title = title }) { insertMention(of: target, for: menu, in: id) }
        }
    }

    private func insertMention(of target: UUID, for menu: MentionMenu, in id: UUID) {
        guard let title = linkText(for: target), let content = page(id)?.blocks.first(where: { $0.id == menu.blockID })?.content,
              // Der Text kann sich inzwischen geändert haben, dann wird nichts ersetzt.
              content.slice(menu.range).text == menu.typed else { return }
        let length = (title as NSString).length
        let link = RichText(title, marks: [TextMark(start: 0, length: length, style: .link, value: PageLink.address(target))])
        let rest = content.slice(menu.range.upperBound..<content.length)
        let space = rest.text.first?.isWhitespace == true ? "" : " "
        mutate(id) { page in
            guard let index = page.index(of: menu.blockID) else { return }
            page.blocks[index].content = content.slice(0..<menu.start) + link + RichText(space) + rest
        }
        focusBlock(menu.blockID, of: id, at: menu.start + length + 1)
    }

    // MARK: Rückverweise

    struct BacklinkItem: Identifiable {
        let page: Page
        let snippet: String?
        var id: UUID { page.id }
    }

    func backlinks(of id: UUID) -> [BacklinkItem] {
        (linkSources[id] ?? []).compactMap(page).sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }.map { source in
            var fresh = source
            for index in fresh.blocks.indices { fresh.blocks[index].content = fresh.blocks[index].content.refreshingPageLinks(linkText) }
            return BacklinkItem(page: source, snippet: Backlinks.snippet(of: id, in: fresh))
        }
    }
}
