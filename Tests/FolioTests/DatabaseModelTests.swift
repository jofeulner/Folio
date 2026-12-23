import Foundation
import FolioCore
import Testing
@testable import Folio

@MainActor
final class DatabaseModelTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private var workspace: URL { folder.appending(path: "Workspace") }

    init() throws { try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func store() -> FileWorkspaceStore { FileWorkspaceStore(root: workspace, backupRoot: folder.appending(path: "Backups")) }

    private func openModel() async -> WorkspaceModel {
        let model = WorkspaceModel(saveDelay: .seconds(600))
        await model.open(store: store(), name: "Test")
        return model
    }

    private func newDatabase(_ model: WorkspaceModel) async throws -> (id: UUID, status: DatabaseProperty) {
        await model.createDatabase()
        let id = try #require(model.selectedPageID)
        return (id, try #require(model.page(id)?.database?.properties.first))
    }

    private func newEntry(_ model: WorkspaceModel, in id: UUID, _ title: String) async throws -> UUID {
        let before = Set(model.entries(of: id).map(\.id))
        await model.createEntry(in: id)
        let entry = try #require(model.entries(of: id).first { !before.contains($0.id) }?.id)
        #expect(model.cellEdit?.pageID == entry)
        model.cellEdit?.text = title
        model.commitCell()
        return entry
    }

    @Test func databaseSurvivesRestart() async throws {
        let model = await openModel()
        let (id, status) = try await newDatabase(model)
        let entry = try await newEntry(model, in: id, "Buch")
        model.toggleOption(status.options![1].id, of: status, in: entry)
        model.addProperty(.number, to: id)
        let number = try #require(model.page(id)?.database?.properties.last)
        model.beginEdit(entry, property: number.id)
        model.cellEdit?.text = "1,5"
        // Saving also commits the cell that is still being typed in.
        #expect(model.hasUnsavedChanges)
        #expect(await model.flushAll().isEmpty)

        let again = await openModel()
        #expect(again.page(id)?.database == model.page(id)?.database)
        #expect(again.page(entry)?.title == "Buch" && again.page(entry)?.parentID == id)
        #expect(again.page(entry)?.values == [status.id: .select(status.options![1].id), number.id: .number(1.5)])
    }

    @Test func leavingThePageKeepsTypedCell() async throws {
        let model = await openModel()
        let (id, _) = try await newDatabase(model)
        await model.createEntry(in: id)
        let entry = try #require(model.cellEdit?.pageID)
        model.cellEdit?.text = "Getippt"
        model.select(entry)
        #expect(model.page(entry)?.title == "Getippt" && model.cellEdit == nil)
    }

    @Test func invalidNumberKeepsOldValue() async throws {
        let model = await openModel()
        let (id, _) = try await newDatabase(model)
        let entry = try await newEntry(model, in: id, "A")
        model.addProperty(.number, to: id)
        let number = try #require(model.page(id)?.database?.properties.last?.id)
        model.setValue(.number(3), of: number, in: entry)
        model.beginEdit(entry, property: number)
        model.cellEdit?.text = "drei"
        model.commitCell()
        #expect(model.page(entry)?.values[number] == .number(3) && model.errorMessage != nil)
    }

    @Test func undoInTableCoversCellsAndColumns() async throws {
        let model = await openModel()
        let (id, status) = try await newDatabase(model)
        let entry = try await newEntry(model, in: id, "A")
        let option = status.options![0].id
        model.toggleOption(option, of: status, in: entry)
        model.changeDatabase(id) { $0.removeProperty(status.id) }
        #expect(model.page(entry)?.values[status.id] == .select(option))
        model.undo()
        #expect(model.page(id)?.database?.properties.map(\.id) == [status.id])
        model.undo()
        #expect(model.page(entry)?.values.isEmpty == true)
        model.redo()
        #expect(model.page(entry)?.values == [status.id: .select(option)])
        model.redo()
        #expect(model.page(id)?.database?.properties.isEmpty == true)
    }

    @Test func undoInTableLeavesTextOfEntriesAlone() async throws {
        let model = await openModel()
        let (id, _) = try await newDatabase(model)
        let entry = try await newEntry(model, in: id, "A")
        model.select(entry)
        let block = try #require(model.page(entry)?.blocks.first?.id)
        model.updateContent(RichText("wichtig"), block: block, of: entry)
        model.select(id)
        model.undo()
        #expect(model.page(entry)?.blocks[0].text == "wichtig")
    }

    @Test func typeChangeIsOneUndoStep() async throws {
        let model = await openModel()
        let (id, _) = try await newDatabase(model)
        let a = try await newEntry(model, in: id, "A"), b = try await newEntry(model, in: id, "B")
        model.addProperty(.text, to: id)
        let property = try #require(model.page(id)?.database?.properties.last?.id)
        model.setValue(.text("7"), of: property, in: a)
        model.setValue(.text("sieben"), of: property, in: b)
        #expect(model.unconvertibleCount(property, to: .number, in: id) == 1)
        model.convertProperty(property, to: .number, in: id)
        #expect(model.page(a)?.values[property] == .number(7))
        #expect(model.page(b)?.values[property] == .text("sieben"), "Nicht Umwandelbares bleibt in der Datei")
        model.undo()
        #expect(model.page(a)?.values[property] == .text("7"))
        #expect(model.page(id)?.database?.property(property)?.kind == .text)
    }

    @Test func boardMovesCardAndOrder() async throws {
        let model = await openModel()
        let (id, status) = try await newDatabase(model)
        let a = try await newEntry(model, in: id, "A"), b = try await newEntry(model, in: id, "B")
        model.selectedViews[id] = model.page(id)?.database?.views[1].id
        let open = status.options![0].id
        model.moveCard(a, to: open, in: id)
        model.moveCard(b, to: open, before: a, in: id)
        #expect(model.rows(of: id).map(\.title) == ["B", "A"])
        #expect(model.page(b)?.values[status.id] == .select(open))
        model.moveCard(b, to: nil, in: id)
        #expect(model.page(b)?.values[status.id] == nil)
    }

    @Test func calendarCreatesAndMovesEntries() async throws {
        let model = await openModel()
        let (id, _) = try await newDatabase(model)
        let day = try #require(CalendarDay("2026-12-21")), other = try #require(CalendarDay("2027-01-04"))
        model.addView(.calendar, to: id)
        // Without a date property nothing happens.
        await model.createEntry(on: day, in: id)
        #expect(model.entries(of: id).isEmpty)
        model.addProperty(.date, to: id)
        let date = try #require(model.page(id)?.database?.properties.last?.id)

        await model.createEntry(on: day, in: id)
        let entry = try #require(model.entries(of: id).first?.id)
        #expect(model.page(entry)?.values[date] == .date(day) && model.cellEdit?.pageID == entry && model.selectedPageID == id)
        model.cellEdit?.text = "Termin"
        // A click on another day only ends the input.
        await model.createEntry(on: other, in: id)
        #expect(model.entries(of: id).map(\.title) == ["Termin"] && model.cellEdit == nil)

        model.moveToDay(entry, other, in: id)
        #expect(model.page(entry)?.values[date] == .date(other))
        model.undo()
        #expect(model.page(entry)?.values[date] == .date(day))
        model.moveToDay(entry, nil, in: id)
        #expect(model.page(entry)?.values[date] == nil && model.rows(of: id).map(\.id) == [entry])
        model.undo()

        #expect(await model.flushAll().isEmpty)
        let again = await openModel()
        #expect(again.page(id)?.database?.views.last?.layout == .calendar)
        #expect(again.page(entry)?.values[date] == .date(day))
    }

    @Test func newEntryMatchesFilterOrOpens() async throws {
        let model = await openModel()
        let (id, status) = try await newDatabase(model)
        let open = status.options![0].id
        model.changeView(id) { $0.filters = [ViewFilter(propertyID: status.id, condition: .equals, value: .select(open))] }
        await model.createEntry(in: id)
        #expect(model.selectedPageID == id && model.rows(of: id).first?.values[status.id] == .select(open))
        model.changeView(id) { $0.filters = [ViewFilter(propertyID: nil, condition: .contains, value: .text("x"))] }
        await model.createEntry(in: id)
        #expect(model.selectedPageID != id, "Ein ausgefilterter neuer Eintrag darf nicht verschwinden")
    }

    @Test func addingOptionSetsIt() async throws {
        let model = await openModel()
        let (id, status) = try await newDatabase(model)
        let entry = try await newEntry(model, in: id, "A")
        model.addOption(named: "Wartet", to: status.id, in: entry)
        let fresh = try #require(model.page(id)?.database?.property(status.id))
        #expect(fresh.options?.last?.name == "Wartet")
        #expect(model.page(entry)?.values[status.id] == .select(fresh.options!.last!.id))
        model.undo()
        #expect(model.page(id)?.database?.property(status.id) == status && model.page(entry)?.values.isEmpty == true)
    }

    @Test func schemaConflictKeepsBothVersions() async throws {
        let model = await openModel()
        let (id, _) = try await newDatabase(model)
        let entry = try await newEntry(model, in: id, "A")
        #expect(await model.flushAll().isEmpty)
        let other = store()
        let seen = try #require(try await other.open().pages.first { $0.page.id == id })
        var external = seen.page
        external.database?.properties[0].name = "Extern"
        _ = try await other.save(external, basedOn: seen.fingerprint)

        model.addProperty(.date, to: id)
        #expect(await model.flushAll().isEmpty)
        let copy = try #require(model.selectedPageID)
        #expect(copy != id && model.page(copy)?.database?.properties.count == 2)
        #expect(model.page(id)?.database?.properties.map(\.name) == ["Extern"])
        #expect(model.page(entry)?.parentID == id)
        model.undo()
        #expect(model.page(copy)?.database?.properties.count == 1)
    }

    @Test func trashingDatabaseHidesEntriesAndRestores() async throws {
        let model = await openModel()
        let (id, _) = try await newDatabase(model)
        let entry = try await newEntry(model, in: id, "Suchwort")
        model.moveToTrash(id)
        #expect(model.search("Suchwort").isEmpty && model.isInTrash(entry))
        model.restore(id)
        #expect(model.search("Suchwort").map(\.pageID) == [entry])
    }

    @Test func exportsCurrentViewAndEntry() async throws {
        let model = await openModel()
        let (id, status) = try await newDatabase(model)
        let entry = try await newEntry(model, in: id, "Buch")
        model.toggleOption(status.options![2].id, of: status, in: entry)
        let table = folder.appending(path: "t.md"), single = folder.appending(path: "e.md")
        try await Panels.writeMarkdown(try #require(model.page(id)), to: table, from: model)
        try await Panels.writeMarkdown(try #require(model.page(entry)), to: single, from: model)
        #expect(try String(contentsOf: table, encoding: .utf8).contains("| Buch | Erledigt |"))
        #expect(try String(contentsOf: single, encoding: .utf8).contains("- **Status:** Erledigt"))
    }

    // MARK: Relations

    /// Tasks with a relation to projects, including the reverse property.
    private func linked(_ model: WorkspaceModel) async throws -> (tasks: UUID, projects: UUID, relation: DatabaseProperty, reverse: DatabaseProperty) {
        let projects = try await newDatabase(model).id
        model.updateTitle("Projekte", of: projects)
        let tasks = try await newDatabase(model).id
        model.updateTitle("Aufgaben", of: tasks)
        model.addRelation(to: projects, in: tasks)
        model.addReverse(try #require(model.reverseOffer))
        let relation = try #require(model.page(tasks)?.database?.properties.last)
        let reverse = try #require(model.page(projects)?.database?.properties.last)
        #expect(relation.name == "Projekte" && reverse.name == "Aufgaben" && reverse.kind == .reverse)
        return (tasks, projects, relation, reverse)
    }

    @Test func linkingFromEitherSideWritesOneFile() async throws {
        let model = await openModel()
        let (tasks, projects, relation, reverse) = try await linked(model)
        let task = try await newEntry(model, in: tasks, "Kartons")
        model.select(projects)
        let project = try await newEntry(model, in: projects, "Umzug")
        #expect(await model.flushAll().isEmpty)
        let before = model.page(project)
        model.toggleLink(task, of: reverse, in: project)
        #expect(model.page(task)?.values[relation.id] == .relation([project]))
        #expect(await model.flushAll().isEmpty)
        #expect(model.page(project) == before, "Die Gegenseite wird nicht geschrieben")

        let again = await openModel()
        let database = try #require(again.page(projects)?.database)
        #expect(database.value(of: reverse, in: try #require(again.page(project)), index: again.pageIndex) == .relation([task]))
        again.select(tasks)
        again.toggleLink(project, of: relation, in: task)
        #expect(again.page(task)?.values[relation.id] == nil)
        #expect(database.value(of: reverse, in: try #require(again.page(project)), index: again.pageIndex) == nil)
    }

    @Test func undoCoversLinksMadeFromOtherSide() async throws {
        let model = await openModel()
        let (tasks, projects, relation, reverse) = try await linked(model)
        let task = try await newEntry(model, in: tasks, "Kartons")
        model.select(projects)
        let project = try await newEntry(model, in: projects, "Umzug")
        model.toggleLink(task, of: reverse, in: project)
        model.undo()
        #expect(model.page(task)?.values[relation.id] == nil && model.page(project)?.title == "Umzug")
        model.redo()
        #expect(model.page(task)?.values[relation.id] == .relation([project]))
    }

    @Test func togglingKeepsLinksToMissingEntries() async throws {
        let model = await openModel()
        let (tasks, projects, relation, _) = try await linked(model)
        let task = try await newEntry(model, in: tasks, "Kartons")
        model.select(projects)
        let project = try await newEntry(model, in: projects, "Umzug")
        let missing = UUID()
        model.setValue(.relation([missing]), of: relation.id, in: task)
        model.toggleLink(project, of: relation, in: task)
        #expect(model.page(task)?.values[relation.id] == .relation([missing, project]))
    }

    @Test func removingRelationRemovesReverseAndUndoRestoresBoth() async throws {
        let model = await openModel()
        let (tasks, projects, relation, reverse) = try await linked(model)
        model.removeProperty(relation.id, from: tasks)
        #expect(model.page(projects)?.database?.property(reverse.id) == nil)
        model.undo()
        #expect(model.page(tasks)?.database?.property(relation.id) == relation)
        #expect(model.page(projects)?.database?.property(reverse.id) == reverse)
    }

    @Test func rollupFollowsChanges() async throws {
        let model = await openModel()
        let (tasks, projects, relation, reverse) = try await linked(model)
        model.addProperty(.number, to: tasks)
        let effort = try #require(model.page(tasks)?.database?.properties.last)
        let task = try await newEntry(model, in: tasks, "Kartons")
        model.select(projects)
        let project = try await newEntry(model, in: projects, "Umzug")
        model.toggleLink(project, of: relation, in: task)
        model.addRollup(over: reverse, to: projects)
        let rollup = try #require(model.page(projects)?.database?.properties.last)
        func value() -> PropertyValue? {
            guard let database = model.page(projects)?.database, let column = database.property(rollup.id), let page = model.page(project)
            else { return nil }
            return database.value(of: column, in: page, index: model.pageIndex)
        }
        #expect(value() == .number(1))
        model.changeProperty(rollup.id, in: projects) {
            $0.function = .sum
            $0.columnID = effort.id
        }
        #expect(value() == nil)
        model.setValue(.number(4), of: effort.id, in: task)
        #expect(value() == .number(4))
        model.moveToTrash(task)
        #expect(value() == nil)
    }

    // MARK: External changes while typing in a cell

    private func changeOutside(_ id: UUID, _ change: (inout Page) -> Void) async throws {
        let other = store()
        let loaded = try #require(try await other.open().pages.first { $0.page.id == id })
        var page = loaded.page
        change(&page)
        guard case .saved = try await other.save(page, basedOn: loaded.fingerprint) else { Issue.record("Nicht gespeichert"); return }
    }

    private func entryWithText(_ model: WorkspaceModel) async throws -> (database: UUID, entry: UUID, text: UUID) {
        let (id, _) = try await newDatabase(model)
        let entry = try await newEntry(model, in: id, "Titel alt")
        model.addProperty(.text, to: id)
        let text = try #require(model.page(id)?.database?.properties.last?.id)
        model.setValue(.text("alt"), of: text, in: entry)
        #expect(await model.flushAll().isEmpty)
        return (id, entry, text)
    }

    private func savedEntries(of id: UUID) async throws -> [Page] { try await store().open().pages.map(\.page).filter { $0.parentID == id } }

    @Test func untouchedCellKeepsExternalChange() async throws {
        let model = await openModel()
        let (id, entry, text) = try await entryWithText(model)
        model.beginEdit(entry, property: text)
        try await changeOutside(entry) { $0.values[text] = .text("neu") }
        await model.reload()
        #expect(model.cellEdit?.text == "neu")
        #expect(await model.flushAll().isEmpty)

        model.beginEdit(entry, property: nil)
        try await changeOutside(entry) { $0.title = "Titel neu" }
        await model.reload()
        #expect(await model.flushAll().isEmpty)
        let saved = try await savedEntries(of: id)
        #expect(saved.map(\.title) == ["Titel neu"] && saved.map { $0.values[text] } == [.text("neu")])
    }

    @Test func typedCellAndExternalChangeAreBothKept() async throws {
        let model = await openModel()
        let (id, entry, text) = try await entryWithText(model)
        model.beginEdit(entry, property: text)
        model.cellEdit?.text = "getippt"
        try await changeOutside(entry) { $0.values[text] = .text("neu") }
        await model.reload()
        #expect(model.cellEdit?.text == "getippt")
        #expect(await model.flushAll().isEmpty)
        let saved = try await savedEntries(of: id)
        #expect(saved.count == 2 && Set(saved.map { $0.values[text] }) == [.text("neu"), .text("getippt")])
        #expect(saved.first { $0.id == entry }?.values[text] == .text("neu"))
    }

    @Test func typedCellFollowsItsConflictCopy() async throws {
        let model = await openModel()
        let (id, entry, text) = try await entryWithText(model)
        model.toggleFavorite(entry)
        model.beginEdit(entry, property: text)
        model.cellEdit?.text = "getippt"
        try await changeOutside(entry) { $0.values[text] = .text("neu") }
        let copy = await model.saveOnce(entry)
        #expect(copy != entry && model.cellEdit?.pageID == copy)
        #expect(await model.flushAll().isEmpty)
        let saved = try await savedEntries(of: id)
        #expect(saved.first { $0.id == entry }?.values[text] == .text("neu"))
        #expect(saved.first { $0.id == copy }?.values[text] == .text("getippt"))
    }

    @Test func typedCellSurvivesExternalDeletion() async throws {
        let model = await openModel()
        let (id, entry, text) = try await entryWithText(model)
        model.beginEdit(entry, property: text)
        model.cellEdit?.text = "getippt"
        try FileManager.default.removeItem(at: workspace.appending(path: "Pages/\(entry.uuidString).json"))
        await model.reload()
        #expect(await model.flushAll().isEmpty)
        #expect(try await savedEntries(of: id).map { $0.values[text] } == [.text("getippt")])
    }

    @Test func cancelledCellShowsExternalChange() async throws {
        let model = await openModel()
        let (_, entry, text) = try await entryWithText(model)
        model.beginEdit(entry, property: text)
        model.cellEdit?.text = "getippt"
        try await changeOutside(entry) { $0.values[text] = .text("neu") }
        await model.reload()
        model.cancelCell()
        for _ in 0..<300 where model.page(entry)?.values[text] != .text("neu") { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.page(entry)?.values[text] == .text("neu"))
    }

    @Test func typedCellSurvivesRemovedColumn() async throws {
        let model = await openModel()
        let (id, entry, text) = try await entryWithText(model)
        model.beginEdit(entry, property: text)
        model.cellEdit?.text = "getippt"
        try await changeOutside(id) { page in page.database?.properties.removeAll { $0.id == text } }
        await model.reload()
        #expect(await model.flushAll().isEmpty)
        #expect(model.errorMessage?.contains("getippt") == true)
        #expect(try await savedEntries(of: id).first { $0.id == entry }?.blocks.last?.text.contains("getippt") == true)
    }

    @Test func typedCellSurvivesRemovedDatabase() async throws {
        let model = await openModel()
        let (id, entry, text) = try await entryWithText(model)
        model.beginEdit(entry, property: text)
        model.cellEdit?.text = "getippt"
        try FileManager.default.removeItem(at: workspace.appending(path: "Pages/\(id.uuidString).json"))
        await model.reload()
        #expect(await model.flushAll().isEmpty)
        #expect(model.errorMessage?.contains("getippt") == true)
        #expect(try await savedEntries(of: id).first { $0.id == entry }?.blocks.last?.text.contains("getippt") == true)
    }

    @Test func typedCellSurvivesChangedColumnType() async throws {
        let model = await openModel()
        let (id, entry, text) = try await entryWithText(model)
        model.beginEdit(entry, property: text)
        model.cellEdit?.text = "getippt"
        try await changeOutside(id) { page in
            page.database?.properties.removeAll { $0.id == text }
            page.database?.properties.append(DatabaseProperty(id: text, name: "Zahl", kind: .number))
        }
        await model.reload()
        #expect(await model.flushAll().isEmpty)
        #expect(try await savedEntries(of: id).first { $0.id == entry }?.blocks.last?.text.contains("getippt") == true)
    }

    @Test func relationOfACopyLeavesTheReverseColumnOfTheOriginal() async throws {
        let model = await openModel()
        let (tasks, projects, relation, reverse) = try await linked(model)
        await model.duplicatePage(tasks)
        let copy = try #require(model.selectedPageID)
        #expect(copy != tasks && model.page(copy)?.database?.property(relation.id) != nil)
        #expect(model.reverseColumn(of: relation.id, in: copy) == nil)
        model.addReverse(ReverseOffer(databaseID: copy, relationID: relation.id, targetID: projects))
        let second = try #require(model.reverseColumn(of: relation.id, in: copy))
        #expect(second.propertyID != reverse.id)
        model.removeProperty(relation.id, from: copy)
        #expect(model.page(projects)?.database?.property(reverse.id) == reverse)
        #expect(model.page(projects)?.database?.property(second.propertyID) == nil)
    }
}
