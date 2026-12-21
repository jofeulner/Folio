import Foundation
import Testing
@testable import FolioCore

final class ImportTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioImportTests-\(UUID().uuidString)")
    private var source: URL { folder.appending(path: "Quelle", directoryHint: .isDirectory) }
    private let idA = String(repeating: "a", count: 32), idB = String(repeating: "b", count: 32), idC = String(repeating: "c", count: 32)

    init() throws { try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func put(_ path: String, _ text: String) throws { try put(path, Data(text.utf8)) }
    private func put(_ path: String, _ data: Data) throws {
        let url = source.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    private func plan(_ urls: [URL]? = nil) throws -> ImportPlan {
        var options = ImportOptions()
        options.temporaryRoot = folder
        return try ImportReader.plan(urls ?? [source], options: options)
    }

    private func page(_ title: String, _ plan: ImportPlan) throws -> Page { try #require(plan.pages.first { $0.title == title }) }

    private func run(_ tool: String, _ arguments: [String], in directory: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    private func blocks(_ text: String) throws -> [Block] {
        try put("Seite.md", text)
        return try page("Seite", plan()).blocks
    }

    // MARK: Blöcke

    @Test func readsBlocksWithNesting() throws {
        let result = try blocks("""
        # Eins
        Erste Zeile
        zweite Zeile

        - a
            - b
              weiter

              Absatz in b
        - [x] fertig
        1. eins
           - tief

        > Zitat
        > zwei

        > [!warning] Achtung

        ```swift
        let x = **1**
        ```

        ---

        #### Klein
        | A | B |
        |---|---|
        | 1 | 2 |
        """)
        #expect(result.map(\.kind) == [
            .heading1, .paragraph, .bulleted, .bulleted, .paragraph, .task, .numbered, .bulleted, .quote, .callout, .code, .divider, .heading3, .table,
        ])
        #expect(result.map(\.indent) == [0, 0, 0, 1, 2, 0, 0, 1, 0, 0, 0, 0, 0, 0])
        #expect(result[1].text == "Erste Zeile\nzweite Zeile" && result[3].text == "b\nweiter" && result[8].text == "Zitat\nzwei")
        #expect(result[5].checked == true && result[9].text == "Achtung")
        #expect(result[10].text == "let x = **1**" && result[10].language == "swift")
        #expect(result[13].table?.rows.map { $0.map(\.content.text) } == [["A", "B"], ["1", "2"]] && result[13].table?.hasHeaderRow == true)
    }

    @Test func readsInlineFormatting() throws {
        let result = try blocks("**fett *beides*** ~~weg~~ `a*b` [Web](https://example.org/a_(b)) snake_case_name 2 * 3 * 4 \\*stern\\* <u>u</u> offen **ende")
        let content = result[0].content
        #expect(content.text == "fett beides weg a*b Web snake_case_name 2 * 3 * 4 *stern* u offen **ende")
        #expect(content.covers(0..<11, with: .bold) && content.covers(5..<11, with: .italic) && !content.covers(0..<5, with: .italic))
        #expect(content.covers(12..<15, with: .strikethrough) && content.covers(16..<19, with: .code))
        #expect(content.covers(20..<23, with: .link, value: "https://example.org/a_(b)"))
        #expect(content.marks.count == 6)
    }

    @Test func readsCalloutsAndToggles() throws {
        let result = try blocks("""
        <aside>
        💡 **Wichtig** hier

        - Punkt
        </aside>

        <aside>
        <img src="https://example.org/i.svg" width="40px" />

        Ohne Symbol
        </aside>

        <details>
        <summary>Mehr</summary>

        Innen
        </details>
        Danach
        """)
        #expect(result.map(\.kind) == [.callout, .bulleted, .callout, .toggle, .paragraph, .paragraph])
        #expect(result.map(\.text) == ["Wichtig hier", "Punkt", "Ohne Symbol", "Mehr", "Innen", "Danach"])
        #expect(result.map(\.indent) == [0, 1, 0, 0, 1, 0])
        #expect(result[0].icon == "💡" && result[0].content.covers(0..<7, with: .bold))
    }

    @Test func exportCanBeImportedAgain() throws {
        var list = Block(kind: .bulleted, text: "Punkt")
        list.indent = 1
        let original = Page(title: "Seite", blocks: [
            Block(kind: .heading2, text: "Titel"), Block(text: "Text fett", marks: [TextMark(start: 5, length: 4, style: .bold)]),
            Block(kind: .bulleted, text: "Liste"), list, Block(kind: .task, text: "Aufgabe", checked: true), Block(kind: .quote, text: "Zitat"),
            Block(kind: .code, text: "a\n\nb"), Block(kind: .divider),
        ])
        let result = try blocks(MarkdownExporter.markdown(for: original))
        #expect(result.map(\.kind) == original.blocks.map(\.kind))
        #expect(result.map(\.content) == original.blocks.map(\.content))
        #expect(result.map(\.indent) == original.blocks.map(\.indent))
    }

    // MARK: Markdown-Ordner

    @Test func buildsTreeWithLinksAndImages() throws {
        try put("Übersicht.md", "Siehe [Plan](Projekte/Plan%20A.md), [[Plan A|den Plan]], [[Fehlt]] und [weg](nicht/da.md).\n\n![](Bilder/Foto%20ä.png)\n\n![[Foto ä.png]]")
        try put("Projekte/Plan A.md", "---\ntitle: Der Plan\ntags: [a]\n---\nZurück zu [Übersicht](../%C3%9Cbersicht.md)")
        try put("Bilder/Foto ä.png", Data([1, 2, 3]))
        try put("Akte.pdf", "x")
        try put(".obsidian/app.md", "geheim")
        let result = try plan()
        let overview = try page("Übersicht", result), projects = try page("Projekte", result), target = try page("Der Plan", result)
        #expect(result.pages.count == 3 && !result.isNotion)
        #expect(overview.parentID == result.rootID && projects.parentID == result.rootID && target.parentID == projects.id)
        #expect(overview.blocks[0].text == "Siehe Plan (Der Plan), den Plan (Der Plan), [[Fehlt]] und weg (nicht/da.md).")
        #expect(overview.linkTargets == [target.id] && target.linkTargets == [overview.id])
        #expect(target.blocks[0].kind == .code && target.blocks[0].text == "tags: [a]")
        // Dasselbe Bild wird nur einmal übernommen.
        #expect(overview.blocks.compactMap(\.asset).count == 2 && result.assets.count == 1)
        #expect(Set(result.warnings.map(\.reason)) == [.unreferenced, .missingTarget("Fehlt"), .missingTarget("nicht/da.md")])
    }

    @Test func attachesLinkedFiles() throws {
        try put("Bild.png", Data([1]))
        try put("Ablage/Akte 1.pdf", "pdf")
        try put("Ablage/daten.csv", "a,b")
        try put("Ablage/5F.pdf", "x")
        try put("Übrig.zip", "x")
        try put("A.md", """
        [Akte 1.pdf](Ablage/Akte%201.pdf)

        Siehe [Akte 1.pdf](Ablage/Akte%201.pdf) und [die Daten](Ablage/daten.csv).

        ![[Akte 1.pdf]]

        [Vertrag \\[neu\\].pdf](<Ablage/5F.pdf>)

        [Foto](Bild.png)
        """)
        let result = try plan()
        let blocks = try page("A", result).blocks
        #expect(blocks.map(\.kind) == [.file, .paragraph, .file, .file, .file, .file, .image])
        #expect(blocks.map(\.text) == ["Akte 1.pdf", "Siehe Akte 1.pdf und die Daten.", "Akte 1.pdf", "daten.csv", "Akte 1.pdf", "Vertrag [neu].pdf", "Foto"])
        #expect(blocks.allSatisfy { $0.content.marks.isEmpty } && blocks[0].fileSize == 3)
        #expect(result.fileCount == 3 && result.imageCount == 1)
        #expect(result.warnings == [ImportWarning(path: "Übrig.zip", reason: .unreferenced)])
        let saved = try PageCodec.decode(PageCodec.encode(page("A", result)))
        #expect(saved.blocks == blocks && saved.schemaVersion == 6)
    }

    @Test func staysInsideSourceFolder() throws {
        try Data("geheim".utf8).write(to: folder.appending(path: "geheim.md"))
        try Data([1]).write(to: folder.appending(path: "geheim.png"))
        try put("A.md", "[x](../geheim.md) ![b](../geheim.png) ![c](/etc/passwd)")
        try FileManager.default.createSymbolicLink(at: source.appending(path: "Link.md"), withDestinationURL: folder.appending(path: "geheim.md"))
        try FileManager.default.createSymbolicLink(at: source.appending(path: "Ordner"), withDestinationURL: folder)
        let result = try plan()
        #expect(result.pages.map(\.title) == ["A"] && result.assets.isEmpty)
        #expect(result.warnings.count { $0.reason == .symbolicLink } == 2)
    }

    @Test func survivesOddFiles() throws {
        try put("Leer.md", "")
        try put("Latin.md", Data([0x47, 0x72, 0xF6, 0xDF, 0x65]))
        try put("Offen.md", "```\nohne Ende\n<aside>")
        try put("Zeichen.md", String(repeating: "*_[`", count: 500))
        let result = try plan()
        #expect(result.pages.count == 4)
        #expect(try page("Latin", result).blocks[0].text == "Größe")
        #expect(try page("Leer", result).blocks.count == 1)
        for page in result.pages { #expect(try PageCodec.decode(PageCodec.encode(page)) == page) }
    }

    @Test func sourceStaysUntouched() throws {
        try put("A/B.md", "Text")
        try put("A.md", "Mehr")
        func state() throws -> [String] {
            try FileManager.default.subpathsOfDirectory(atPath: source.path).sorted().map { path in
                let url = source.appending(path: path)
                let date = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                return "\(path) \(date!.timeIntervalSince1970) \((try? Data(contentsOf: url))?.count ?? -1)"
            }
        }
        let before = try state()
        let result = try plan()
        #expect(try state() == before)
        // Ordner und Datei gleichen Namens werden eine Seite.
        #expect(result.pages.count == 2 && result.pages[1].parentID == result.pages[0].id)
    }

    // MARK: Notion

    private func putNotion() throws {
        try put("Start \(idA).md", "# Start mit langem Titel\n\n[Aufgaben](Start%20\(idA)/Aufgaben%20\(idB).csv)\n\nSiehe [Kartons](https://www.notion.so/Kartons-\(idC)?pvs=4)")
        let base = "Start \(idA)/Aufgaben \(idB)"
        let head = "\u{FEFF}Name,Status,Aufwand,Fällig,Erledigt,Tags,Notiz\n"
        let rows = #"""
        Kartons,Offen,5,"December 21, 2026",Yes,"a, b","Zeile 1
        Zeile ""2"""
        Streichen,Offen,"1,250.5",,No,a,
        Doppelt,Fertig,,"January 5, 2027",No,b,erste
        Doppelt,Fertig,7,,No,"a, b",zweite
        """#
        try put(base + ".csv", head + "Kartons,Offen,5,,Yes,a,")
        try put(base + "_all.csv", head + rows)
        try put(base + "/Kartons \(idC).md", "# Kartons\n\nStatus: Offen\nAufwand: 5\nErledigt: Yes\n\nBei Müller bestellen")
        try put(base + "/Doppelt \(String(repeating: "d", count: 32)).md", "# Doppelt\n\nStatus: Fertig\nAufwand: 7\nNotiz: zweite\n\nText zwei")
        try put(base + "/Ohne Zeile \(String(repeating: "e", count: 32)).md", "# Ohne Zeile\n\nStatus: Offen\n\nText")
    }

    private func checkNotion(_ result: ImportPlan) throws {
        #expect(result.isNotion && result.databaseCount == 1 && result.pageCount == 6 && result.warnings.isEmpty)
        let start = try page("Start mit langem Titel", result), tasks = try page("Aufgaben", result), boxes = try page("Kartons", result)
        let database = try #require(tasks.database)
        #expect(tasks.parentID == start.id && start.blocks[0].kind == .page && start.blocks[0].pageID == tasks.id)
        #expect(start.linkTargets == [tasks.id, boxes.id])
        // Bei "Erledigt" fehlt einer Datei der Wert. Deshalb Auswahl statt Kontrollkästchen.
        #expect(database.properties.map(\.kind) == [.select, .number, .date, .select, .multiSelect, .text])
        #expect(database.views.map(\.layout) == [.table, .board])
        func text(_ index: Int, _ page: Page) -> String { database.text(of: database.properties[index], in: page, locale: Locale(identifier: "de_DE")) }
        #expect(text(0, boxes) == "Offen" && text(1, boxes) == "5" && text(2, boxes) == "2026-12-21" && text(4, boxes) == "a, b")
        #expect(text(5, boxes) == "Zeile 1\nZeile \"2\"")
        #expect(boxes.blocks.map(\.text) == ["Bei Müller bestellen"])
        #expect(text(1, try page("Streichen", result)) == "1250,5")
        // Von zwei gleichen Titeln bekommt der passende die Datei.
        let twins = result.pages.filter { $0.title == "Doppelt" }
        #expect(twins.map { text(5, $0) } == ["erste", "zweite"] && twins.map { $0.blocks[0].text } == ["", "Text zwei"])
        #expect(text(0, try page("Ohne Zeile", result)) == "Offen")
        for page in result.pages { #expect(try PageCodec.decode(PageCodec.encode(page)) == page) }
    }

    @Test func readsNotionFolder() throws {
        try putNotion()
        try checkNotion(plan())
    }

    @Test func readsNestedNotionArchive() throws {
        try putNotion()
        let inner = folder.appending(path: "zip", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", ["-c", "-k", source.path, inner.appending(path: "Export-Part-1.zip").path], in: folder)
        let archive = folder.appending(path: "Export.zip")
        try run("/usr/bin/ditto", ["-c", "-k", inner.path, archive.path], in: folder)
        let result = try plan([archive])
        try checkNotion(result)
        #expect(result.temporaryFolder != nil)
    }

    @Test func refusesDangerousArchives() throws {
        try Data("x".utf8).write(to: folder.appending(path: "boese.md"))
        try run("/usr/bin/zip", ["-q", "../auf.zip", "../boese.md"], in: source)
        #expect(throws: ImportError.unsafeArchive) { try plan([folder.appending(path: "auf.zip")]) }
        try FileManager.default.createSymbolicLink(at: source.appending(path: "raus"), withDestinationURL: folder)
        try run("/usr/bin/zip", ["-q", "-y", "../link.zip", "raus"], in: source)
        #expect(throws: ImportError.unsafeArchive) { try plan([folder.appending(path: "link.zip")]) }
        try Data("kein Archiv".utf8).write(to: folder.appending(path: "kaputt.zip"))
        #expect(throws: ImportError.unreadableArchive) { try plan([folder.appending(path: "kaputt.zip")]) }
        try run("/usr/bin/zip", ["-q", "../gut.zip", "raus/boese.md"], in: source)
        #expect(throws: ImportError.archiveTooLarge) {
            try ArchiveExtractor.extract(folder.appending(path: "gut.zip"), to: folder.appending(path: "ziel"), sizeLimit: 0)
        }
        let rest = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("FolioImport-") }
        #expect(rest.isEmpty, "Nach einem Fehler bleibt kein entpackter Ordner")
    }

    @Test(arguments: [
        (["007", "123"], PropertyKind.text), (["1", "2.5", "-3"], .number), (["12345678901234567890"], .text), (["5 %"], .text),
        (["December 21, 2026 3:00 PM"], .text), (["December 21, 2026", "2026-01-02", ""], .date), (["February 30, 2026"], .text),
        (["https://example.org", ""], .url), (["Yes", "No"], .checkbox), (["Yes", ""], .text), (["Hallo, Welt", "Noch, etwas"], .text), (["a", "a", "b", "b"], .select),
    ])
    func infersOnlyLosslessTypes(values: [String], kind: PropertyKind) {
        #expect(ColumnInference.column(named: "S", values: values).property.kind == kind)
    }

    @Test func measuresThousandPages() throws {
        for number in 0..<1000 {
            try put("Ordner \(number % 20)/Seite \(number).md", (0..<30).map { "Absatz \($0) mit **fett** und [[Seite \((number + 1) % 1000)]]" }.joined(separator: "\n\n"))
        }
        let start = ContinuousClock.now
        #expect(try plan().pages.count == 1020)
        let time = ContinuousClock.now - start
        print("MESSUNG Import lesen \(time)")
    }
}
