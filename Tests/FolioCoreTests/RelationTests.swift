import Foundation
import Testing
@testable import FolioCore

struct RelationTests {
    /// Aufgaben zeigen auf Projekte. Projekte haben Gegenspalte und Auswertungen.
    private struct Fixture {
        let taskDB = UUID(), projectDB = UUID()
        let relation = UUID(), reverse = UUID(), effort = UUID(), sum = UUID(), count = UUID()
        var tasks: Database, projects: Database
        var pages: [Page]
        let move: Page, tax: Page

        init() {
            let view = SavedView(name: "T", layout: .table)
            tasks = Database(properties: [
                DatabaseProperty(id: relation, name: "Projekt", kind: .relation, databaseID: projectDB),
                DatabaseProperty(id: effort, name: "Aufwand", kind: .number),
            ], views: [view])
            projects = Database(properties: [
                DatabaseProperty(id: reverse, name: "Aufgaben", kind: .reverse, databaseID: taskDB, relationID: relation),
                DatabaseProperty(id: sum, name: "Summe", kind: .rollup, relationID: reverse, columnID: effort, function: .sum),
                DatabaseProperty(id: count, name: "Anzahl", kind: .rollup, relationID: reverse, function: .count),
            ], views: [view])
            move = Page(parentID: projectDB, title: "Umzug", position: 1)
            tax = Page(parentID: projectDB, title: "Steuer", position: 2)
            var taskPage = Page(id: taskDB, title: "Aufgaben"), projectPage = Page(id: projectDB, title: "Projekte")
            taskPage.database = tasks
            projectPage.database = projects
            pages = [taskPage, projectPage, move, tax]
            for (position, item) in [("Kartons", 5.0), ("Streichen", 7.5)].enumerated() {
                var task = Page(parentID: taskDB, title: item.0, position: Double(position))
                task.values = [relation: .relation([move.id]), effort: .number(item.1)]
                pages.append(task)
            }
        }

        func text(_ property: UUID, _ page: Page) -> String {
            projects.text(of: projects.property(property)!, in: page, index: PageIndex(pages), locale: Locale(identifier: "de_DE"))
        }
    }

    @Test func bothDirectionsAndRollupsAgree() {
        let f = Fixture()
        let index = PageIndex(f.pages)
        #expect(f.tasks.text(of: f.tasks.property(f.relation)!, in: f.pages[4], index: index) == "Umzug")
        #expect(f.text(f.reverse, f.move) == "Kartons, Streichen")
        #expect(f.text(f.sum, f.move) == "12,5" && f.text(f.count, f.move) == "2")
        #expect(f.text(f.reverse, f.tax) == "" && f.text(f.sum, f.tax) == "" && f.text(f.count, f.tax) == "0")
    }

    @Test func trashedAndMissingEntriesDisappearButStayStored() {
        var f = Fixture()
        f.pages[4].trashedAt = Date()
        #expect(f.text(f.reverse, f.move) == "Streichen" && f.text(f.sum, f.move) == "7,5")
        let withoutProject = PageIndex(f.pages.filter { $0.id != f.move.id })
        #expect(f.tasks.value(of: f.tasks.property(f.relation)!, in: f.pages[5], index: withoutProject) == nil)
        #expect(f.pages[5].values[f.relation] == .relation([f.move.id]))
    }

    @Test func removedRelationLeavesComputedColumnsEmpty() {
        var f = Fixture()
        f.tasks.removeProperty(f.relation)
        f.pages[0].database = f.tasks
        #expect(f.text(f.reverse, f.move) == "" && f.text(f.count, f.move) == "0")
    }

    @Test(arguments: [(RollupFunction.count, 2.0), (.sum, 12.5), (.average, 6.25), (.min, 5), (.max, 7.5)])
    func functions(function: RollupFunction, expected: Double) {
        var f = Fixture()
        f.projects.properties[1].function = function
        #expect(f.projects.value(of: f.projects.properties[1], in: f.move, index: PageIndex(f.pages)) == .number(expected))
    }

    @Test func selfReferenceEnds() {
        let id = UUID(), relation = UUID(), rollup = UUID()
        var page = Page(id: id, title: "DB")
        let database = Database(properties: [
            DatabaseProperty(id: relation, name: "Selbst", kind: .relation, databaseID: id),
            // Zeigt auf sich selbst statt auf eine Zahlenspalte.
            DatabaseProperty(id: rollup, name: "Kreis", kind: .rollup, relationID: relation, columnID: rollup, function: .sum),
        ], views: [SavedView(name: "T", layout: .table)])
        page.database = database
        var entry = Page(parentID: id, title: "A")
        entry.values = [relation: .relation([entry.id])]
        let index = PageIndex([page, entry])
        #expect(database.value(of: database.properties[0], in: entry, index: index) == .relation([entry.id]))
        #expect(database.value(of: database.properties[1], in: entry, index: index) == nil)
    }

    @Test func sortsAndFiltersByComputedColumns() {
        let f = Fixture()
        let index = PageIndex(f.pages)
        var view = f.projects.views[0]
        view.sort = ViewSort(propertyID: f.count, ascending: true)
        #expect(f.projects.rows([f.move, f.tax], in: view, index: index).map(\.title) == ["Steuer", "Umzug"])
        view.filters = [ViewFilter(propertyID: f.reverse, condition: .equals, value: .select(f.pages[4].id))]
        #expect(f.projects.rows([f.move, f.tax], in: view, index: index).map(\.title) == ["Umzug"])
        view.filters = [ViewFilter(propertyID: f.reverse, condition: .isEmpty)]
        #expect(f.projects.rows([f.move, f.tax], in: view, index: index).map(\.title) == ["Steuer"])
        var tasks = f.tasks.views[0]
        tasks.filters = [ViewFilter(propertyID: f.relation, condition: .equals, value: .select(f.move.id))]
        #expect(f.tasks.defaults(for: tasks) == [f.relation: .relation([f.move.id])])
    }

    @Test func formatFourRoundTripAndStrictness() throws {
        let f = Fixture()
        for page in [f.pages[0], f.pages[1], f.pages[4]] {
            let data = try PageCodec.encode(page)
            #expect(page.schemaVersion == 4)
            #expect(try PageCodec.decode(data) == page)
            let old = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"schemaVersion\" : 4", with: "\"schemaVersion\" : 3")
            #expect(throws: PageFormatError.invalidValue("schemaVersion")) { try PageCodec.decode(Data(old.utf8)) }
        }
        #expect(f.move.schemaVersion == 2)
        var broken = f.pages[0]
        broken.database?.properties[0].databaseID = nil
        let data = try PageCodec.encode(broken)
        #expect(throws: PageFormatError.invalidValue("database.properties")) { try PageCodec.decode(data) }
    }

    @Test func relationsCountAsBacklinks() {
        let f = Fixture()
        #expect(Backlinks.index(f.pages)[f.move.id] == [f.pages[4].id, f.pages[5].id])
    }

    @Test func measuresThousandLinkedEntries() {
        var f = Fixture()
        let projects = (0..<100).map { Page(parentID: f.projectDB, title: "P\($0)", position: Double($0)) }
        f.pages += projects + (0..<1000).map { number in
            var task = Page(parentID: f.taskDB, title: "A\(number)", position: Double(number))
            task.values = [f.relation: .relation([projects[number % 100].id]), f.effort: .number(1)]
            return task
        }
        var view = f.projects.views[0]
        view.sort = ViewSort(propertyID: f.sum)
        let time = ContinuousClock().measure {
            #expect(f.projects.rows(projects, in: view, index: PageIndex(f.pages)).count == 100)
        }
        print("MESSUNG Auswertungen \(time)")
    }
}
