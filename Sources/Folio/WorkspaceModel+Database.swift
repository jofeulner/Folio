import FolioCore
import Foundation

struct ReverseOffer: Equatable {
    let databaseID: UUID
    let relationID: UUID
    let targetID: UUID
}

extension WorkspaceModel {
    // MARK: Lesen

    /// Die Datenbankseite, zu der ein Eintrag gehört.
    func databasePage(of entry: Page) -> Page? {
        entry.parentID.flatMap(page).flatMap { $0.database == nil ? nil : $0 }
    }

    func entries(of id: UUID) -> [Page] { drafts.filter { $0.parentID == id && $0.trashedAt == nil } }

    func currentView(of id: UUID) -> SavedView? {
        guard let views = page(id)?.database?.views else { return nil }
        return views.first { $0.id == selectedViews[id] } ?? views.first
    }

    func rows(of id: UUID) -> [Page] {
        guard let database = page(id)?.database, let view = currentView(of: id) else { return [] }
        return database.rows(entries(of: id), in: view, index: pageIndex)
    }

    // MARK: Anlegen

    /// Sofort benutzbar: eine Status-Spalte, dazu Tabelle und Board.
    static func starterDatabase() -> Database {
        let status = DatabaseProperty(name: L("Status"), kind: .select, options: [
            SelectOption(name: L("Offen"), color: .red), SelectOption(name: L("In Arbeit"), color: .yellow),
            SelectOption(name: L("Erledigt"), color: .green),
        ])
        return Database(properties: [status], views: [
            SavedView(name: L("Tabelle"), layout: .table), SavedView(name: L("Board"), layout: .board, groupBy: status.id),
        ])
    }

    func createDatabase(parentID: UUID? = nil) async {
        guard let id = await addPage(parentID: parentID, configure: { $0.database = Self.starterDatabase() }) else { return }
        select(id)
        focusTitle(of: id)
    }

    /// Übernimmt die Werte der aktiven Filter, damit der Eintrag sichtbar bleibt. Gelingt das nicht, wird er geöffnet.
    func createEntry(in id: UUID, values: [UUID: PropertyValue] = [:], opensEntry: Bool = false) async {
        guard let database = page(id)?.database, let view = currentView(of: id) else { return }
        commitCell()
        let initial = database.defaults(for: view).merging(values) { $1 }
        guard let entry = await addPage(parentID: id, configure: { $0.values = initial }) else { return }
        guard selectedPageID == id else { return }
        if opensEntry || !rows(of: id).contains(where: { $0.id == entry }) {
            select(entry)
            focusTitle(of: entry)
        } else {
            beginEdit(entry, property: nil)
        }
    }

    // MARK: Zellen

    func setValue(_ value: PropertyValue?, of property: UUID, in entry: UUID) {
        mutate(entry) { $0.values[property] = value }
    }

    func beginEdit(_ entry: UUID, property id: UUID?) {
        commitCell()
        guard let page = page(entry) else { return }
        var text = page.title
        if let id {
            guard let database = databasePage(of: page)?.database, let property = database.property(id) else { return }
            text = database.text(of: property, in: page)
        }
        cellEdit = CellEdit(pageID: entry, propertyID: id, text: text)
    }

    func cancelCell() { cellEdit = nil }

    /// Übernimmt den getippten Text. Auch Seitenwechsel, Sichern und Beenden rufen dies auf.
    func commitCell() {
        guard let edit = cellEdit else { return }
        cellEdit = nil
        guard let page = page(edit.pageID) else { return }
        guard let id = edit.propertyID else {
            return mutate(edit.pageID) { $0.title = edit.text.replacingOccurrences(of: "\n", with: " ") }
        }
        guard let database = databasePage(of: page)?.database, let property = database.property(id),
              edit.text != database.text(of: property, in: page) else { return }
        let text = edit.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return setValue(nil, of: id, in: edit.pageID) }
        switch property.kind {
        case .number:
            if let number = PropertyValue.parseNumber(text) {
                setValue(.number(number), of: id, in: edit.pageID)
            } else {
                errorMessage = L("„\(text)“ ist keine Zahl. Der bisherige Wert bleibt erhalten.")
            }
        case .url: setValue(.url(LinkAddress.normalized(text) ?? text), of: id, in: edit.pageID)
        case .text: setValue(.text(edit.text), of: id, in: edit.pageID)
        case .select, .multiSelect, .date, .checkbox, .relation, .reverse, .rollup: break
        }
    }

    /// Wählt eine Auswahl an oder ab.
    func toggleOption(_ option: UUID, of property: DatabaseProperty, in entry: UUID) {
        guard let page = page(entry), let database = databasePage(of: page)?.database else { return }
        let current = database.value(of: property, in: page)
        if property.kind == .select {
            setValue(current == .select(option) ? nil : .select(option), of: property.id, in: entry)
        } else {
            var ids: [UUID] = if case .multiSelect(let ids) = current { ids } else { [] }
            if ids.contains(option) { ids.removeAll { $0 == option } } else { ids.append(option) }
            setValue(ids.isEmpty ? nil : .multiSelect(ids), of: property.id, in: entry)
        }
    }

    /// Legt eine Auswahl an und setzt sie im Eintrag, als ein Schritt.
    func addOption(named name: String, to property: UUID, in entry: UUID) {
        guard let page = page(entry), let databaseID = databasePage(of: page)?.id else { return }
        var option: UUID?
        grouped {
            changeProperty(property, in: databaseID) { option = $0.optionID(named: name) }
            guard let option, let fresh = self.page(databaseID)?.database?.property(property) else { return }
            let isSet = switch self.page(entry)?.values[property] {
            case .select(let id): id == option
            case .multiSelect(let ids): ids.contains(option)
            default: false
            }
            if !isSet { toggleOption(option, of: fresh, in: entry) }
        }
    }

    /// Karte im Board ablegen: Wert setzen und, ohne Sortierung, vor der Zielkarte einreihen.
    func moveCard(_ entry: UUID, to option: UUID?, before target: UUID? = nil, in id: UUID) {
        guard let database = page(id)?.database, let view = currentView(of: id), let property = database.groupProperty(of: view),
              page(entry)?.parentID == id else { return }
        setValue(option.map(PropertyValue.select), of: property.id, in: entry)
        if view.sort == nil, let target, target != entry { movePage(entry, .before(target)) }
    }

    /// Setzt oder entfernt das Datum eines Eintrags im Kalender.
    func moveToDay(_ entry: UUID, _ day: CalendarDay?, in id: UUID) {
        guard let database = page(id)?.database, let view = currentView(of: id), let property = database.dateProperty(of: view),
              page(entry)?.parentID == id else { return }
        commitCell()
        setValue(day.map(PropertyValue.date), of: property.id, in: entry)
    }

    /// Klick auf einen freien Tag. Wird gerade ein Titel getippt, beendet der Klick nur die Eingabe.
    func createEntry(on day: CalendarDay, in id: UUID) async {
        if cellEdit != nil { return commitCell() }
        guard let database = page(id)?.database, let view = currentView(of: id), let property = database.dateProperty(of: view) else { return }
        await createEntry(in: id, values: [property.id: .date(day)])
    }

    // MARK: Aufbau

    /// Fasst Änderungen an mehreren Seiten zu einem Schritt für ⌘Z zusammen.
    private func grouped(_ body: () -> Void) {
        let outer = stepGroup
        stepGroup = outer ?? UUID()
        body()
        stepGroup = outer
    }

    func changeDatabase(_ id: UUID, _ kind: PageHistory.Change = .step, _ body: (inout Database) -> Void) {
        mutate(id, kind) { page in
            if var database = page.database {
                body(&database)
                page.database = database
            }
        }
    }

    func changeProperty(
        _ property: UUID, in id: UUID, _ kind: PageHistory.Change = .step, _ body: (inout DatabaseProperty) -> Void
    ) {
        changeDatabase(id, kind) { database in
            if let index = database.properties.firstIndex(where: { $0.id == property }) { body(&database.properties[index]) }
        }
    }

    func changeView(_ id: UUID, _ kind: PageHistory.Change = .step, _ body: (inout SavedView) -> Void) {
        guard let view = currentView(of: id) else { return }
        changeDatabase(id, kind) { database in
            if let index = database.views.firstIndex(where: { $0.id == view.id }) { body(&database.views[index]) }
        }
    }

    func addProperty(_ kind: PropertyKind, to id: UUID) {
        let hasOptions = kind == .select || kind == .multiSelect
        append(DatabaseProperty(name: kind.label, kind: kind, options: hasOptions ? [] : nil), to: id)
    }

    /// Hängt die Spalte an, bei Bedarf mit einer Nummer im Namen.
    private func append(_ property: DatabaseProperty, to id: UUID) {
        commitCell()
        changeDatabase(id) { database in
            let names = Set(database.properties.map(\.name))
            var new = property, number = 2
            while names.contains(new.name) {
                new.name = "\(property.name) \(number)"
                number += 1
            }
            database.properties.append(new)
        }
    }

    /// Entfernt mit einer Verknüpfung auch ihre Gegenspalte, die sonst leer stehen bliebe.
    func removeProperty(_ property: UUID, from id: UUID) {
        commitCell()
        let reverse = reverseColumn(of: property, in: id)
        grouped {
            changeDatabase(id) { $0.removeProperty(property) }
            if let reverse { changeDatabase(reverse.databaseID) { $0.removeProperty(reverse.propertyID) } }
        }
    }

    // MARK: Verknüpfungen

    /// Datenbanken außerhalb des Papierkorbs, nach Titel.
    var databases: [Page] {
        drafts.filter { $0.database != nil && !isInTrash($0.id) }.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
    }

    func addRelation(to target: UUID, in id: UUID) {
        guard let page = page(target), page.database != nil else { return }
        let property = DatabaseProperty(
            name: page.title.isEmpty ? PropertyKind.relation.label : page.title, kind: .relation, databaseID: target
        )
        append(property, to: id)
        reverseOffer = ReverseOffer(databaseID: id, relationID: property.id, targetID: target)
    }

    func reverseColumn(of relation: UUID, in id: UUID) -> (databaseID: UUID, propertyID: UUID)? {
        guard let property = page(id)?.database?.property(relation), property.kind == .relation, let target = property.databaseID,
              let reverse = page(target)?.database?.properties.first(where: { $0.kind == .reverse && $0.relationID == relation })
        else { return nil }
        return (target, reverse.id)
    }

    /// Zeigt die Verknüpfung auch in der Zieldatenbank an. Dort wird nur die Spalte gespeichert, keine Werte.
    func addReverse(_ offer: ReverseOffer) {
        guard let source = page(offer.databaseID), reverseColumn(of: offer.relationID, in: offer.databaseID) == nil else { return }
        append(DatabaseProperty(
            name: source.title.isEmpty ? PropertyKind.reverse.label : source.title, kind: .reverse,
            databaseID: offer.databaseID, relationID: offer.relationID
        ), to: offer.targetID)
    }

    func addRollup(over relation: DatabaseProperty, to id: UUID) {
        append(DatabaseProperty(
            name: L("Anzahl \(relation.name)"), kind: .rollup, relationID: relation.id, function: .count
        ), to: id)
    }

    /// Verknüpft oder trennt. Bei einer Gegenspalte ändert das den anderen Eintrag, denn nur dort steht der Wert.
    func toggleLink(_ target: UUID, of property: DatabaseProperty, in entry: UUID) {
        let (owner, column, linked) = property.kind == .reverse ? (target, property.relationID, entry) : (entry, property.id, target)
        guard let column, let page = page(owner) else { return }
        // Auch gerade nicht geladene Verknüpfungen bleiben in der Liste.
        var ids: [UUID] = if case .relation(let ids) = page.values[column] { ids } else { [] }
        if ids.contains(linked) { ids.removeAll { $0 == linked } } else { ids.append(linked) }
        setValue(ids.isEmpty ? nil : .relation(ids), of: column, in: owner)
    }

    /// Zahl der Einträge, deren Wert nach dem Typwechsel nicht mehr angezeigt würde.
    func unconvertibleCount(_ property: UUID, to kind: PropertyKind, in id: UUID) -> Int {
        page(id)?.database?.converting(property, to: kind, entries: entries(of: id)).unconvertible ?? 0
    }

    func convertProperty(_ property: UUID, to kind: PropertyKind, in id: UUID) {
        commitCell()
        guard let conversion = page(id)?.database?.converting(property, to: kind, entries: entries(of: id)) else { return }
        grouped {
            changeDatabase(id) { $0 = conversion.database }
            for (entry, value) in conversion.values { setValue(value, of: property, in: entry) }
        }
    }

    func addView(_ layout: SavedView.Layout, to id: UUID) {
        let view = SavedView(name: layout.label, layout: layout)
        changeDatabase(id) { $0.views.append(view) }
        selectedViews[id] = view.id
    }

    func removeView(_ view: UUID, from id: UUID) {
        changeDatabase(id) { if $0.views.count > 1 { $0.views.removeAll { $0.id == view } } }
    }
}
