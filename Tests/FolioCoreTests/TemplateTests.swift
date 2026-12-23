import Foundation
import Testing
@testable import FolioCore

struct TemplateTests {
    private func template(_ title: String, below parent: UUID? = nil) -> Page {
        var page = Page(parentID: parent, title: title)
        page.isTemplate = true
        return page
    }

    @Test func onlyTemplatesNeedVersion8() throws {
        let page = template("Protokoll")
        let data = try PageCodec.encode(page)
        #expect(page.schemaVersion == 8 && Page(title: "Normal").schemaVersion == 2)
        #expect(try PageCodec.decode(data) == page)
        #expect(!String(decoding: try PageCodec.encode(Page(title: "Normal")), as: UTF8.self).contains("template"))
        let old = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"schemaVersion\" : 8", with: "\"schemaVersion\" : 7")
        #expect(throws: PageFormatError.invalidValue("schemaVersion")) { try PageCodec.decode(Data(old.utf8)) }
    }

    @Test func treeListsTemplatesSeparately() throws {
        var database = Page(title: "Datenbank")
        database.database = Database(properties: [], views: [SavedView(name: "Tabelle", layout: .table)])
        let parent = Page(title: "Oben"), nested = template("Verschachtelt", below: parent.id), top = template("Protokoll")
        let child = Page(parentID: top.id, title: "Kind"), entry = template("Eintragsvorlage", below: database.id)
        let below = Page(parentID: entry.id, title: "Unter Eintragsvorlage")
        var trashed = template("Weg")
        trashed.trashedAt = Date(timeIntervalSince1970: 0)
        let tree = PageTree(pages: [database, parent, nested, top, child, entry, below, trashed])
        #expect(tree.roots.map(\.title) == ["Datenbank", "Oben"] && tree.roots[1].children.isEmpty)
        #expect(tree.templates.map(\.title) == ["Protokoll", "Verschachtelt"])
        #expect(try #require(tree.templates.first).children.map(\.title) == ["Kind"])
        #expect(tree.orphans.isEmpty && tree.cyclic.isEmpty)
    }

    @Test func templatesAreNeitherEntriesNorBacklinks() {
        let relation = DatabaseProperty(name: "Projekt", kind: .relation, databaseID: UUID())
        var database = Page(title: "Datenbank"), target = Page(title: "Ziel")
        database.database = Database(properties: [relation], views: [SavedView(name: "Tabelle", layout: .table)])
        target.parentID = relation.databaseID
        var pattern = template("Vorlage", below: database.id), entry = Page(parentID: database.id, title: "Eintrag")
        pattern.values = [relation.id: .relation([target.id])]
        entry.values = pattern.values
        let pages = [database, target, pattern, entry]
        let index = PageIndex(pages)
        #expect(index.entries(of: database.id).map(\.title) == ["Eintrag"])
        let reverse = DatabaseProperty(name: "Zurück", kind: .reverse, databaseID: database.id, relationID: relation.id)
        #expect(index.linking(to: target.id, by: reverse) == [entry.id])
        #expect(Backlinks.index(pages)[target.id] == [entry.id])
    }
}
