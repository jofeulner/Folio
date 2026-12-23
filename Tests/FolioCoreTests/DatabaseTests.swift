import Foundation
import Testing
@testable import FolioCore

struct DatabaseTests {
    private let open = SelectOption(name: "Offen", color: .red), done = SelectOption(name: "Erledigt")
    private let status: DatabaseProperty
    private let amount = DatabaseProperty(name: "Menge", kind: .number)
    private let due = DatabaseProperty(name: "Fällig", kind: .date)
    private let note = DatabaseProperty(name: "Notiz", kind: .text)
    private let table = SavedView(name: "Tabelle", layout: .table)
    private let database: Database
    private let entries: [Page]

    init() {
        status = DatabaseProperty(name: "Status", kind: .select, options: [open, done])
        database = Database(properties: [status, amount, due, note], views: [table, SavedView(name: "Board", layout: .board, groupBy: status.id)])
        var a = Page(title: "A", position: 1), b = Page(title: "B", position: 2), c = Page(title: "C", position: 3)
        a.values = [status.id: .select(done.id), amount.id: .number(10), note.id: .text("Äpfel, Birnen")]
        b.values = [status.id: .select(open.id), amount.id: .number(9.5), due.id: .date(CalendarDay("2026-12-21")!)]
        c.values = [note.id: .text("12")]
        entries = [c, a, b]
    }

    private func titles(sort: ViewSort? = nil, _ filters: ViewFilter...) -> String {
        var view = table
        view.sort = sort
        view.filters = filters
        return database.rows(entries, in: view).map(\.title).joined()
    }

    @Test func roundTripsAsVersionThree() throws {
        var page = Page(title: "DB")
        #expect(page.schemaVersion == 2)
        page.database = database
        page.database?.views[0].sort = ViewSort(propertyID: nil, ascending: false)
        page.database?.views[0].filters = [ViewFilter(propertyID: due.id, condition: .less, value: .date(CalendarDay("2026-01-31")!))]
        page.database?.views[0].widths = [SavedView.titleColumn: 300]
        #expect(page.schemaVersion == 3)
        #expect(try PageCodec.decode(PageCodec.encode(page)) == page)
        for entry in entries { #expect(try PageCodec.decode(PageCodec.encode(entry)) == entry) }
        var all = Page()
        all.values = [UUID(): .checkbox(true), UUID(): .url("x"), UUID(): .multiSelect([open.id]), UUID(): .number(0.1)]
        #expect(try PageCodec.decode(PageCodec.encode(all)) == all)
    }

    @Test(arguments: [
        ("\"number\" : 10", "\"number\" : \"10\""), ("\"number\" : 10", "\"formula\" : 10"),
        ("\"number\" : 10", "\"number\" : 10, \"text\" : \"x\""), ("2026-12-21", "2026-02-30"),
        ("\"schemaVersion\" : 3", "\"schemaVersion\" : 2"), ("\"layout\" : \"board\"", "\"layout\" : \"timeline\""),
        ("\"layout\" : \"board\"", "\"layout\" : \"board\", \"neu\" : 1"),
    ])
    func rejectsInvalidDatabases(old: String, new: String) throws {
        var page = entries[1]
        page.values[due.id] = .date(CalendarDay("2026-12-21")!)
        page.database = database
        let text = String(decoding: try PageCodec.encode(page), as: UTF8.self)
        let broken = text.replacingOccurrences(of: old, with: new)
        #expect(broken != text)
        #expect(throws: PageFormatError.self) { try PageCodec.decode(Data(broken.utf8)) }
    }

    @Test func calendarNeedsVersionSeven() throws {
        var page = Page(title: "DB")
        page.database = database
        var calendar = SavedView(name: "Kalender", layout: .calendar)
        calendar.dateBy = due.id
        page.database?.views.append(calendar)
        #expect(page.schemaVersion == 7)
        let data = try PageCodec.encode(page)
        #expect(try PageCodec.decode(data) == page)
        // Older apps recognize by the version number that they must not touch the page.
        let old = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"schemaVersion\" : 7", with: "\"schemaVersion\" : 6")
        #expect(throws: PageFormatError.self) { try PageCodec.decode(Data(old.utf8)) }
    }

    @Test func calendarSplitsRowsByDay() throws {
        let view = SavedView(name: "K", layout: .calendar)
        #expect(database.dateProperty(of: view) == due)
        let (dated, undated) = database.days(database.rows(entries, in: view), by: due)
        #expect(dated.mapValues { $0.map(\.title) } == [CalendarDay("2026-12-21")!: ["B"]])
        #expect(undated.map(\.title) == ["A", "C"])

        var changed = database
        let second = DatabaseProperty(name: "Start", kind: .date)
        changed.properties.append(second)
        changed.views.append(view)
        changed.views[2].dateBy = second.id
        #expect(changed.dateProperty(of: changed.views[2]) == second)
        #expect(changed.converting(second.id, to: .text, entries: []).database.views[2].dateBy == nil)
        changed.removeProperty(second.id)
        #expect(changed.views[2].dateBy == nil && changed.dateProperty(of: changed.views[2]) == due)
        changed.removeProperty(due.id)
        #expect(changed.dateProperty(of: changed.views[2]) == nil)
    }

    @Test func monthsConsistOfFullWeeks() throws {
        func weeks(_ day: String, _ firstWeekday: Int) throws -> [[String?]] {
            CalendarMonth(try #require(CalendarDay(day))).weeks(firstWeekday: firstWeekday).map { $0.map { $0?.iso } }
        }
        // December 1, 2026 is a Tuesday.
        let december = try weeks("2026-12-21", 2)
        #expect(december.count == 5 && december[0][0] == "2026-11-30" && december[0][1] == "2026-12-01" && december[4][6] == "2027-01-03")
        #expect(try weeks("2026-12-21", 1)[0][0] == "2026-11-29")
        // February 2027 starts on a Monday and fills exactly four weeks, August 2026 needs six.
        #expect(try weeks("2027-02-01", 2).count == 4)
        #expect(try weeks("2026-08-01", 2).count == 6)
        #expect(try weeks("2028-02-01", 2).joined().contains("2028-02-29"))
        for month in 1...12 {
            for start in 1...7 {
                let days = CalendarMonth(CalendarDay(year: 2026, month: month, day: 1)!).weeks(firstWeekday: start).joined().compactMap { $0 }
                #expect(days.count % 7 == 0 && days == days.sorted() && Set(days).count == days.count)
            }
        }
    }

    @Test func monthsStayInsideValidYears() throws {
        let december = CalendarMonth(CalendarDay("2026-12-21")!)
        #expect(december.adding(1).firstDay.iso == "2027-01-01" && december.adding(-12).firstDay.iso == "2025-12-01")
        let first = december.adding(-1_000_000), last = december.adding(1_000_000)
        #expect(first.firstDay.iso == "0001-01-01" && last.firstDay.iso == "9999-12-01")
        for month in [first, last] {
            for start in 1...7 { #expect(month.weeks(firstWeekday: start).joined().compactMap { $0 }.filter(month.contains).count == 31) }
        }
    }

    @Test func rejectsMissingViewsAndDuplicateIDs() throws {
        var page = Page()
        page.database = Database(properties: [], views: [])
        #expect(throws: PageFormatError.self) { try PageCodec.decode(PageCodec.encode(page)) }
        page.database = Database(properties: [status, status], views: [table])
        #expect(throws: PageFormatError.self) { try PageCodec.decode(PageCodec.encode(page)) }
    }

    @Test func sortsWithEmptyValuesLast() {
        #expect(titles() == "ABC")
        #expect(titles(sort: ViewSort(propertyID: nil, ascending: false)) == "CBA")
        #expect(titles(sort: ViewSort(propertyID: amount.id)) == "BAC")
        #expect(titles(sort: ViewSort(propertyID: amount.id, ascending: false)) == "ABC")
        #expect(titles(sort: ViewSort(propertyID: status.id)) == "BAC")
        #expect(titles(sort: ViewSort(propertyID: UUID())) == "ABC")
    }

    @Test func filtersCombineWithAnd() {
        #expect(titles(ViewFilter(propertyID: status.id, condition: .equals, value: .select(open.id))) == "B")
        #expect(titles(ViewFilter(propertyID: status.id, condition: .notEquals, value: .select(done.id))) == "BC")
        #expect(titles(ViewFilter(propertyID: status.id, condition: .isEmpty)) == "C")
        #expect(titles(ViewFilter(propertyID: amount.id, condition: .greater, value: .number(9))) == "AB")
        #expect(titles(ViewFilter(propertyID: due.id, condition: .less, value: .date(CalendarDay("2027-01-01")!))) == "B")
        #expect(titles(ViewFilter(propertyID: note.id, condition: .contains, value: .text("äpfel"))) == "A")
        #expect(titles(ViewFilter(propertyID: nil, condition: .contains, value: .text("b"))) == "B")
        #expect(titles(
            ViewFilter(propertyID: amount.id, condition: .isNotEmpty),
            ViewFilter(propertyID: status.id, condition: .equals, value: .select(done.id))
        ) == "A")
        // Half filled in or without a property: hides nothing.
        #expect(titles(ViewFilter(propertyID: status.id, condition: .equals)) == "ABC")
        #expect(titles(ViewFilter(propertyID: UUID(), condition: .isEmpty)) == "ABC")
    }

    @Test func newEntriesFitTheFilter() {
        var view = table
        view.filters = [
            ViewFilter(propertyID: status.id, condition: .equals, value: .select(open.id)),
            ViewFilter(propertyID: amount.id, condition: .greater, value: .number(1)),
        ]
        #expect(database.defaults(for: view) == [status.id: .select(open.id)])
    }

    @Test func boardCollectsUnknownOptions() {
        var stray = Page(title: "D")
        stray.values = [status.id: .select(UUID())]
        let groups = database.groups(entries + [stray], by: status)
        #expect(groups.map { $0.option?.name } == [nil, "Offen", "Erledigt"])
        #expect(groups.map { $0.entries.map(\.title) } == [["C", "D"], ["B"], ["A"]])
    }

    @Test func removingColumnKeepsValuesAndCleansViews() {
        var database = database
        database.views[0].sort = ViewSort(propertyID: status.id)
        database.views[0].filters = [ViewFilter(propertyID: status.id, condition: .isEmpty)]
        database.removeProperty(status.id)
        #expect(database.views[0].sort == nil && database.views[0].filters == [] && database.views[1].groupBy == nil)
        #expect(entries[1].values[status.id] != nil)
        #expect(database.rows(entries, in: database.views[0]).count == 3)
    }

    @Test func conversionReportsWhatDoesNotFit() {
        let toNumber = database.converting(note.id, to: .number, entries: entries)
        #expect(toNumber.values == [entries[0].id: .number(12)] && toNumber.unconvertible == 1)
        let toTags = database.converting(note.id, to: .multiSelect, entries: entries)
        #expect(toTags.unconvertible == 0)
        #expect(toTags.database.property(note.id)?.options?.map(\.name) == ["Äpfel", "Birnen", "12"])
        let toText = database.converting(status.id, to: .text, entries: entries)
        #expect(toText.values[entries[1].id] == .text("Erledigt") && toText.database.views[1].groupBy == nil)
    }

    @Test func parsesNumbersAndDays() {
        #expect(["1,5", "1.234,5", "1,234.5", " 7 ", "x", "", "inf"].map(PropertyValue.parseNumber) == [1.5, 1234.5, 1234.5, 7, nil, nil, nil])
        #expect(CalendarDay("21.12.2026")?.iso == "2026-12-21")
        #expect(CalendarDay("2026-02-29") == nil && CalendarDay("morgen") == nil)
        for zone in ["Pacific/Kiritimati", "America/Los_Angeles", "Europe/Berlin"] {
            let zone = TimeZone(identifier: zone)!, day = CalendarDay("2026-03-29")!
            #expect(CalendarDay(day.date(timeZone: zone), timeZone: zone) == day)
        }
    }

    @Test func exportsViewAsMarkdownTable() {
        var view = table
        view.hidden = [amount.id, due.id]
        view.sort = ViewSort(propertyID: nil, ascending: false)
        var entries = entries
        entries[1].title = "A|B"
        #expect(MarkdownExporter.table(for: Page(title: "Liste"), database: database, view: view, entries: entries) == """
        # Liste

        | Name | Status | Notiz |
        | --- | --- | --- |
        | C |  | 12 |
        | B | Offen |  |
        | A\\|B | Erledigt | Äpfel, Birnen |

        """)
    }

    @Test func entriesStayOutOfTheSidebarButInSearch() {
        var parent = Page(title: "DB")
        parent.database = database
        var entry = entries[1]
        entry.parentID = parent.id
        let tree = PageTree(pages: [parent, entry, Page(parentID: entry.id, title: "Tief")])
        #expect(tree.roots.map(\.title) == ["DB"] && tree.roots[0].children.isEmpty && tree.roots[0].isDatabase)
        #expect(tree.orphans.isEmpty && tree.cyclic.isEmpty)
        #expect(PageSearch.hits(for: "birnen", in: [parent, entry]).map(\.pageID) == [entry.id])
    }

    @Test func thousandEntriesLoadAndSortQuickly() async throws {
        let folder = try TemporaryFolder()
        let store = folder.store()
        _ = try await store.open()
        for index in 0..<1000 {
            var entry = Page(title: "Eintrag \(index)", position: Double(index))
            entry.values = [amount.id: .number(Double(index * 7 % 1000)), status.id: .select(open.id)]
            try PageCodec.encode(entry).write(to: folder.pageURL(entry.id))
        }
        let clock = ContinuousClock()
        let start = clock.now
        let pages = try await store.load().pages.map(\.page)
        let loaded = clock.now
        var view = table
        view.sort = ViewSort(propertyID: amount.id)
        let rows = database.rows(pages, in: view)
        print("MESSUNG laden \(loaded - start), sortieren \(clock.now - loaded)")
        #expect(rows.count == 1000 && rows.first?.title == "Eintrag 0")
        #expect(clock.now - start < .seconds(10))
    }

    @Test(arguments: [SavedView.Layout.list, .gallery]) func listAndGalleryNeedVersionEight(layout: SavedView.Layout) throws {
        var page = Page(title: "DB")
        page.database = database
        page.database?.views.append(SavedView(name: "Neu", layout: layout))
        #expect(page.schemaVersion == 8)
        let data = try PageCodec.encode(page)
        #expect(try PageCodec.decode(data) == page)
        let old = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"schemaVersion\" : 8", with: "\"schemaVersion\" : 7")
        #expect(throws: PageFormatError.invalidValue("schemaVersion")) { try PageCodec.decode(Data(old.utf8)) }
    }

    @Test func cardShowsCoverOrFirstImage() {
        var page = Page(title: "Karte"), empty = Block(kind: .image), first = Block(kind: .image), second = Block(kind: .image), file = Block(kind: .file)
        #expect(page.previewImage == nil)
        first.asset = "eins.png"
        second.asset = "zwei.png"
        file.asset = "bericht.pdf"
        empty.asset = nil
        page.blocks = [Block(text: "Text"), file, empty, first, second]
        #expect(page.previewImage == PageCover(asset: "eins.png"))
        page.cover = PageCover(preset: "ocean")
        #expect(page.previewImage == PageCover(preset: "ocean"))
    }

    // MARK: Several criteria

    @Test func furtherCriteriaDecideTies() {
        var view = table, entries = entries, twin = Page(title: "D", position: 4)
        twin.values = [status.id: .select(done.id), amount.id: .number(3)]
        entries.append(twin)
        func titles() -> String { database.rows(entries, in: view).map(\.title).joined() }
        view.sorts = [ViewSort(propertyID: status.id), ViewSort(propertyID: amount.id)]
        #expect(view.sort == ViewSort(propertyID: status.id) && view.thenBy == [ViewSort(propertyID: amount.id)])
        #expect(titles() == "BDAC")
        view.sorts = [ViewSort(propertyID: status.id), ViewSort(propertyID: nil, ascending: true)]
        #expect(titles() == "BADC")
        // A criterion without a property is skipped, the next one still applies.
        view.sorts = [ViewSort(propertyID: UUID()), ViewSort(propertyID: nil, ascending: false)]
        #expect(titles() == "DCBA")
        view.sorts = [ViewSort(propertyID: nil)]
        #expect(view.thenBy == nil)
        view.sorts = []
        #expect(view.sort == nil && view.thenBy == nil && titles() == "ABCD")
    }

    @Test func oneMatchingConditionCanBeEnough() {
        var view = table
        let isOpen = ViewFilter(propertyID: status.id, condition: .equals, value: .select(open.id))
        let isTwelve = ViewFilter(propertyID: note.id, condition: .equals, value: .text("12"))
        view.filters = [isOpen, isTwelve]
        func titles() -> String { database.rows(entries, in: view).map(\.title).joined() }
        #expect(titles() == "")
        view.matchAny = true
        #expect(titles() == "BC")
        // One value is enough for a new entry to stay visible.
        #expect(database.defaults(for: view) == [status.id: .select(open.id)])
        // A condition that is not filled in yet must not make everything visible.
        view.filters = [isOpen, ViewFilter(propertyID: note.id, condition: .contains), ViewFilter(propertyID: note.id, condition: .contains, value: .text(""))]
        #expect(titles() == "B")
        view.filters = [ViewFilter(propertyID: status.id, condition: .equals), ViewFilter(propertyID: UUID(), condition: .isEmpty)]
        #expect(titles() == "ABC")
    }

    @Test func totalsCalculateOverRows() {
        let done = DatabaseProperty(name: "Fertig", kind: .checkbox)
        var database = database, entries = entries
        database.properties.append(done)
        entries[1].values[done.id] = .checkbox(true)
        entries[2].values[done.id] = .checkbox(false)
        func total(_ total: ColumnTotal, _ property: DatabaseProperty) -> Double? { database.total(total, of: property, in: entries) }
        #expect([.sum, .average, .min, .max].map { total($0, amount) } == [19.5, 9.75, 9.5, 10])
        #expect(total(.filled, amount) == 2 && total(.empty, amount) == 1 && total(.filled, status) == 2)
        #expect(total(.checked, done) == 1)
        #expect(total(.sum, note) == nil && database.total(.sum, of: amount, in: []) == nil && database.total(.filled, of: amount, in: []) == 0)
        #expect(ColumnTotal.available(for: .text) == [.filled, .empty] && ColumnTotal.available(for: .checkbox) == [.checked])
        #expect(ColumnTotal.available(for: .rollup).contains(.sum))
    }

    @Test func severalCriteriaNeedVersionEight() throws {
        let changes: [(inout SavedView) -> Void] = [
            { $0.sorts = [ViewSort(propertyID: nil), ViewSort(propertyID: amount.id, ascending: false)] },
            { $0.matchAny = true }, { $0.totals = [amount.id.uuidString: .sum] },
        ]
        for change in changes {
            var page = Page(title: "DB")
            page.database = database
            #expect(page.schemaVersion == 3)
            change(&page.database!.views[0])
            #expect(page.schemaVersion == 8)
            let data = try PageCodec.encode(page)
            #expect(try PageCodec.decode(data) == page)
            let old = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"schemaVersion\" : 8", with: "\"schemaVersion\" : 7")
            #expect(throws: PageFormatError.invalidValue("schemaVersion")) { try PageCodec.decode(Data(old.utf8)) }
        }
    }

    @Test func columnChangesCleanSortsAndTotals() {
        var database = database
        database.views[0].sorts = [ViewSort(propertyID: status.id), ViewSort(propertyID: amount.id)]
        database.views[0].totals = [status.id.uuidString: .filled, amount.id.uuidString: .sum]
        let converted = database.converting(amount.id, to: .text, entries: entries).database
        #expect(converted.views[0].totals == [status.id.uuidString: .filled])
        database.removeProperty(status.id)
        #expect(database.views[0].sorts == [ViewSort(propertyID: amount.id)] && database.views[0].totals == [amount.id.uuidString: .sum])
        database.removeProperty(amount.id)
        #expect(database.views[0].sorts.isEmpty && database.views[0].totals == nil)
    }

    @Test func leftoverMatchModeDisappearsWithTheFilters() {
        var database = database
        database.views[0].filters = [ViewFilter(propertyID: status.id, condition: .isEmpty), ViewFilter(propertyID: amount.id, condition: .isEmpty)]
        database.views[0].matchAny = true
        #expect(database.converting(amount.id, to: .text, entries: entries).database.views[0].matchAny == nil)
        database.removeProperty(status.id)
        #expect(database.views[0].matchAny == nil && database.views[0].filters?.count == 1)
    }
}
