import Foundation
import Testing
@testable import FolioCore

final class CSVTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private let german = Locale(identifier: "de_DE"), english = Locale(identifier: "en_US")

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func read(_ text: String, _ name: String = "Ausgaben.csv") throws -> (database: Database, entries: [Page]) {
        let url = folder.appending(path: name)
        try Data(text.utf8).write(to: url)
        let plan = try ImportReader.plan([url])
        #expect(plan.databaseCount == 1 && plan.warnings.isEmpty)
        let page = try #require(plan.pages.first)
        #expect(page.title == "Ausgaben" && page.parentID == plan.rootID)
        return (try #require(page.database), plan.pages.filter { $0.parentID == page.id })
    }

    private func texts(_ result: (database: Database, entries: [Page]), _ column: Int) -> [String] {
        result.entries.map { result.database.text(of: result.database.properties[column], in: $0, locale: english) }
    }

    @Test(arguments: [",", ";", "\t"]) func chosenFileBecomesDatabase(separator: String) throws {
        let lines = [["Name", "Menge", "Tag"], ["Brot", "3", "2026-12-21"], ["\"Käse\(separator) alt\"", "4", "24.12.2026"]]
        let result = try read(lines.map { $0.joined(separator: separator) }.joined(separator: "\r\n"))
        #expect(result.entries.map(\.title) == ["Brot", "Käse\(separator) alt".replacingOccurrences(of: "\t", with: "\t")])
        #expect(result.database.properties.map(\.name) == ["Menge", "Tag"] && result.database.properties.map(\.kind) == [.number, .date])
        #expect(texts(result, 1) == ["2026-12-21", "2026-12-24"])
    }

    @Test func semicolonMeansDecimalComma() throws {
        let result = try read("Name;Preis;Klein;Punkt;Unklar;Groß\nA;12,50;1,250;1.5;1.250;1.250.000\nB;1.250,75;2,125;2.25;2.500;3")
        #expect(texts(result, 0) == ["12.5", "1250.75"] && texts(result, 1) == ["1.25", "2.125"] && texts(result, 2) == ["1.5", "2.25"])
        // Could be 1250 or 1.25. Nothing is guessed.
        #expect(result.database.properties[3].kind == .text && texts(result, 3) == ["1.250", "2.500"])
        #expect(texts(result, 4) == ["1250000", "3"])
        #expect(texts(try read("Name,Preis\nA,\"1,250\"\nB,2.5"), 0) == ["1250", "2.5"])
    }

    @Test func surplusCellsAreKept() throws {
        let result = try read("Name,Notiz\nA,x,mehr\nB")
        #expect(result.database.properties.map(\.name) == ["Notiz", ""] && texts(result, 1) == ["mehr", ""])
    }

    @Test func fileInFolderStaysAttachment() throws {
        try Data("a,b".utf8).write(to: folder.appending(path: "daten.csv"))
        try Data("[Daten](daten.csv)".utf8).write(to: folder.appending(path: "Seite.md"))
        let plan = try ImportReader.plan([folder])
        #expect(plan.databaseCount == 0 && plan.fileCount == 1)
    }

    @Test func exportFollowsViewAndRegion() throws {
        let amount = DatabaseProperty(name: "Menge", kind: .number), note = DatabaseProperty(name: "Notiz; lang", kind: .text)
        let done = DatabaseProperty(name: "Fertig", kind: .checkbox), hidden = DatabaseProperty(name: "Intern", kind: .text)
        var view = SavedView(name: "T", layout: .table)
        view.hidden = [hidden.id]
        view.sorts = [ViewSort(propertyID: amount.id, ascending: false)]
        view.filters = [ViewFilter(propertyID: amount.id, condition: .isNotEmpty)]
        let database = Database(properties: [amount, note, done, hidden], views: [view])
        var a = Page(title: "A \"eins\""), b = Page(title: "B, zwei"), c = Page(title: "C")
        a.values = [amount.id: .number(1.25), note.id: .text("Zeile 1\nZeile 2"), hidden.id: .text("geheim")]
        b.values = [amount.id: .number(1250.5), done.id: .checkbox(true)]
        c.values = [note.id: .text("ohne Menge")]
        #expect(CSVExporter.table(database: database, view: view, entries: [a, b, c], locale: german)
            == "Name;Menge;\"Notiz; lang\";Fertig\r\nB, zwei;1250,5;;Yes\r\n\"A \"\"eins\"\"\";1,25;\"Zeile 1\nZeile 2\";No\r\n")
        #expect(CSVExporter.table(database: database, view: view, entries: [b], locale: english)
            == "Name,Menge,Notiz; lang,Fertig\r\n\"B, zwei\",1250.5,,Yes\r\n")
        // What Folio writes, it reads back.
        for locale in [german, english] {
            let result = try read("\u{FEFF}" + CSVExporter.table(database: database, view: view, entries: [a, b, c], locale: locale))
            #expect(result.entries.map(\.title) == ["B, zwei", "A \"eins\""])
            #expect(result.database.properties.map(\.kind) == [.number, .text, .checkbox])
            #expect(texts(result, 0) == ["1250.5", "1.25"] && texts(result, 1) == ["", "Zeile 1\nZeile 2"] && texts(result, 2) == ["✓", ""])
        }
    }
}
