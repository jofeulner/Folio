import AppKit
import FolioCore
import SwiftUI

/// Farbiges Schild einer Auswahl.
struct OptionChip: View {
    let option: SelectOption

    var body: some View {
        Text(verbatim: option.name.isEmpty ? L("Ohne Namen") : option.name)
            .font(.system(size: 13))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.theme(option.color.map(Theme.background) ?? Theme.selected), in: .rect(cornerRadius: 3))
            .foregroundStyle(.theme(Theme.text))
    }
}

/// Wert zum Ansehen, etwa auf Karten.
struct PropertyValueLabel: View {
    @Environment(WorkspaceModel.self) private var model
    let database: Database
    let property: DatabaseProperty
    let entry: Page

    var body: some View {
        switch database.value(of: property, in: entry, index: model.pageIndex) {
        case nil: EmptyView()
        case .relation(let ids): HStack(spacing: 4) { ForEach(ids, id: \.self) { EntryChip(entryID: $0) } }
        case .select(let id): if let option = property.option(id) { OptionChip(option: option) }
        case .multiSelect(let ids):
            HStack(spacing: 4) { ForEach(ids.compactMap(property.option)) { OptionChip(option: $0) } }
        case .checkbox(let isOn):
            HStack(spacing: 5) {
                CheckboxMark(isOn: isOn)
                Text(verbatim: property.name).font(.system(size: 13))
            }
        case .date(let day): Text(day.date(), format: .dateTime.day().month().year()).font(.system(size: 13))
        case .text, .number, .url:
            Text(verbatim: database.text(of: property, in: entry, index: model.pageIndex)).font(.system(size: 13)).lineLimit(2)
        }
    }
}

/// Verknüpfter Eintrag mit Symbol und Titel.
struct EntryChip: View {
    @Environment(WorkspaceModel.self) private var model
    let entryID: UUID

    var body: some View {
        let entry = model.page(entryID)
        HStack(spacing: 4) {
            PageIcon(icon: entry?.icon, isDatabase: entry?.database != nil, size: 11)
            Text(verbatim: displayTitle(entry?.title ?? "")).font(.system(size: 13)).lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(.theme(Theme.selected), in: .rect(cornerRadius: 3))
        .foregroundStyle(.theme(Theme.text))
    }
}

struct CheckboxMark: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(isOn ? .theme(Theme.accent) : Color.clear)
            .strokeBorder(isOn ? .theme(Theme.accent) : .theme(Theme.secondaryText), lineWidth: 1.5)
            .overlay {
                if isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) }
            }
            .frame(width: 16, height: 16)
    }
}

/// Textfeld einer Zelle. Der Entwurf liegt im Modell, damit er Seitenwechsel und Beenden übersteht.
struct CellTextField: View {
    @Environment(WorkspaceModel.self) private var model
    let entryID: UUID
    let propertyID: UUID?
    let label: String
    @FocusState private var isFocused: Bool

    private var isEditing: Bool { model.cellEdit?.pageID == entryID && model.cellEdit?.propertyID == propertyID }

    var body: some View {
        TextField(label, text: Binding { isEditing ? model.cellEdit?.text ?? "" : "" } set: { if isEditing { model.cellEdit?.text = $0 } })
            .textFieldStyle(.plain)
            .labelsHidden()
            .focused($isFocused)
            .onAppear { isFocused = true }
            .onSubmit { if isEditing { model.commitCell() } }
            .onExitCommand { if isEditing { model.cancelCell() } }
            .onChange(of: isFocused) { _, focused in if !focused, isEditing { model.commitCell() } }
            .accessibilityLabel(label)
    }
}

/// Bearbeitbarer Wert, in der Tabelle und über dem Text eines Eintrags.
struct PropertyCell: View {
    @Environment(WorkspaceModel.self) private var model
    let database: Database
    let property: DatabaseProperty
    let entry: Page
    /// Text für leere Werte, in der Tabelle leer.
    var placeholder = ""
    @State private var isPresented = false

    private var isEditing: Bool { model.cellEdit?.pageID == entry.id && model.cellEdit?.propertyID == property.id }

    var body: some View {
        content
            .font(.system(size: 14))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var content: some View {
        switch property.kind {
        case .checkbox:
            let isOn = database.value(of: property, in: entry) == .checkbox(true)
            Button { model.setValue(.checkbox(!isOn), of: property.id, in: entry.id) } label: { CheckboxMark(isOn: isOn).contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityLabel(property.name)
                .accessibilityValue(isOn ? L("Erledigt") : L("Offen"))
                .accessibilityAddTraits(.isToggle)
        case .select, .multiSelect:
            opener { isPresented = true }
                .popover(isPresented: $isPresented, arrowEdge: .bottom) { OptionPicker(property: property, entry: entry) { isPresented = false } }
        case .date:
            opener { isPresented = true }
                .popover(isPresented: $isPresented, arrowEdge: .bottom) { datePicker }
        case .relation, .reverse:
            HStack(spacing: 4) {
                // Auf der Eintragsseite öffnet ein Klick auf das Schild den Eintrag.
                if !placeholder.isEmpty, case .relation(let ids) = database.value(of: property, in: entry, index: model.pageIndex) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(ids, id: \.self) { id in
                                Button { model.select(id) } label: { EntryChip(entryID: id) }.buttonStyle(.plain).help(L("Öffnen"))
                            }
                        }
                    }
                    Button { isPresented = true } label: { Image(systemName: "pencil").font(.system(size: 11)) }
                        .buttonStyle(HoverButtonStyle(padding: 3))
                        .foregroundStyle(.theme(Theme.secondaryText))
                        .help(L("Verknüpfungen bearbeiten"))
                        .accessibilityLabel(L("Verknüpfungen bearbeiten"))
                } else {
                    opener { isPresented = true }
                }
            }
            .popover(isPresented: $isPresented, arrowEdge: .bottom) { EntryPicker(database: database, property: property, entry: entry) }
        case .rollup:
            Text(verbatim: database.text(of: property, in: entry, index: model.pageIndex))
                .lineLimit(1)
                .accessibilityLabel(property.name)
                .accessibilityValue(spokenValue)
        case .text, .number, .url:
            if isEditing {
                CellTextField(entryID: entry.id, propertyID: property.id, label: property.name)
            } else {
                HStack(spacing: 4) {
                    opener { model.beginEdit(entry.id, property: property.id) }
                    if property.kind == .url, let url = LinkAddress.url(database.text(of: property, in: entry)) {
                        Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.right").font(.system(size: 11)) }
                            .buttonStyle(HoverButtonStyle(padding: 3))
                            .foregroundStyle(.theme(Theme.secondaryText))
                            .help(L("Link öffnen"))
                            .accessibilityLabel(L("Link öffnen"))
                    }
                }
            }
        }
    }

    private func opener(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if database.value(of: property, in: entry, index: model.pageIndex) == nil {
                    Text(verbatim: placeholder).foregroundStyle(.theme(Theme.placeholder))
                } else {
                    PropertyValueLabel(database: database, property: property, entry: entry).lineLimit(1)
                }
            }
            // Ohne minWidth wüchse die Zelle mit vielen Schildern über ihre Spalte hinaus.
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .clipped()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(property.name)
        .accessibilityValue(spokenValue)
    }

    private var spokenValue: String {
        let text = database.text(of: property, in: entry, index: model.pageIndex)
        return text.isEmpty ? L("Leer") : text
    }

    private var datePicker: some View {
        let day: CalendarDay? = if case .date(let day) = database.value(of: property, in: entry) { day } else { nil }
        return VStack(spacing: 8) {
            DatePicker(property.name, selection: Binding { day?.date() ?? Date() } set: {
                model.setValue(.date(CalendarDay($0)), of: property.id, in: entry.id)
            }, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            HStack {
                Button(L("Heute")) { model.setValue(.date(CalendarDay(Date())), of: property.id, in: entry.id) }
                Spacer()
                if day != nil {
                    Button(L("Entfernen")) {
                        isPresented = false
                        model.setValue(nil, of: property.id, in: entry.id)
                    }
                }
            }
        }
        .padding(12)
    }
}

/// Auswahl suchen, anlegen, umbenennen und färben.
private struct OptionPicker: View {
    @Environment(WorkspaceModel.self) private var model
    let property: DatabaseProperty
    let entry: Page
    let close: () -> Void
    @State private var query = ""
    @State private var renaming: UUID?
    @FocusState private var isFocused: Bool

    private var name: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var options: [SelectOption] {
        (property.options ?? []).filter { renaming != nil || name.isEmpty || $0.name.localizedCaseInsensitiveContains(name) }
    }
    private var chosen: [UUID] {
        switch entry.values[property.id] {
        case .select(let id): [id]
        case .multiSelect(let ids): ids
        default: []
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(renaming == nil ? L("Suchen oder anlegen") : L("Neuer Name"), text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onAppear { isFocused = true }
                .onSubmit(submit)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) { ForEach(options, content: row) }
            }
            .frame(maxHeight: 240)
            if renaming == nil, !name.isEmpty, !(property.options ?? []).contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
                Button(L("„\(name)“ anlegen"), systemImage: "plus") { create() }.buttonStyle(HoverButtonStyle())
            }
        }
        .padding(10)
        .frame(width: 250)
    }

    private func row(_ option: SelectOption) -> some View {
        HStack(spacing: 4) {
            Button {
                model.toggleOption(option.id, of: property, in: entry.id)
                if property.kind == .select { close() }
            } label: {
                HStack {
                    OptionChip(option: option)
                    Spacer(minLength: 0)
                    if chosen.contains(option.id) { Image(systemName: "checkmark").font(.system(size: 11)) }
                }
            }
            .buttonStyle(HoverButtonStyle())
            .accessibilityAddTraits(chosen.contains(option.id) ? .isSelected : [])
            Menu {
                Button(L("Umbenennen")) {
                    renaming = option.id
                    query = option.name
                    isFocused = true
                }
                Menu(L("Farbe")) {
                    Button(L("Standard")) { change(option.id) { $0.color = nil } }
                    ForEach(BlockColor.allCases, id: \.self) { color in Button(color.label) { change(option.id) { $0.color = color } } }
                }
                Button(L("Löschen"), role: .destructive) { edit { $0.options?.removeAll { $0.id == option.id } } }
            } label: { Image(systemName: "ellipsis").font(.system(size: 11)).frame(width: 14, height: 14) }
                .menuStyle(.button).buttonStyle(HoverButtonStyle(padding: 3)).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(L("Auswahl bearbeiten"))
        }
    }

    private func submit() {
        if let id = renaming {
            if !name.isEmpty { change(id) { $0.name = name } }
            renaming = nil
            query = ""
        } else if !name.isEmpty {
            create()
        }
    }

    private func create() {
        model.addOption(named: name, to: property.id, in: entry.id)
        query = ""
        if property.kind == .select { close() }
    }

    private func edit(_ body: (inout DatabaseProperty) -> Void) {
        if let id = model.databasePage(of: entry)?.id { model.changeProperty(property.id, in: id, .step, body) }
    }

    private func change(_ option: UUID, _ body: (inout SelectOption) -> Void) {
        edit { property in
            if let index = property.options?.firstIndex(where: { $0.id == option }) { body(&property.options![index]) }
        }
    }
}

/// Einträge der verknüpften Datenbank suchen und an- oder abwählen.
private struct EntryPicker: View {
    @Environment(WorkspaceModel.self) private var model
    let database: Database
    let property: DatabaseProperty
    let entry: Page
    @State private var query = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        let index = model.pageIndex
        let chosen: [UUID] = if case .relation(let ids) = database.value(of: property, in: entry, index: index) { ids } else { [] }
        let needle = query.trimmingCharacters(in: .whitespaces)
        let all = property.databaseID.map(index.entries) ?? []
        let hits = all.filter { needle.isEmpty || $0.title.localizedCaseInsensitiveContains(needle) }
        VStack(alignment: .leading, spacing: 6) {
            TextField(L("Einträge suchen"), text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onAppear { isFocused = true }
                .onSubmit { if let first = hits.first, !needle.isEmpty { model.toggleLink(first.id, of: property, in: entry.id) } }
            if hits.isEmpty {
                Text(verbatim: all.isEmpty ? L("Die verknüpfte Datenbank hat keine Einträge.") : L("Nichts gefunden."))
                    .font(.system(size: 13)).foregroundStyle(.theme(Theme.secondaryText)).padding(6)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(hits) { hit in
                        let isChosen = chosen.contains(hit.id)
                        Button { model.toggleLink(hit.id, of: property, in: entry.id) } label: {
                            HStack(spacing: 6) {
                                PageIcon(icon: hit.icon, isDatabase: hit.database != nil, size: 13).frame(width: 18)
                                Text(verbatim: displayTitle(hit.title)).lineLimit(1)
                                Spacer(minLength: 0)
                                if isChosen { Image(systemName: "checkmark").font(.system(size: 11)) }
                            }
                        }
                        .buttonStyle(HoverButtonStyle())
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                }
            }
            .frame(height: min(CGFloat(hits.count) * 30, 260))
        }
        .padding(10)
        .frame(width: 280)
    }
}

/// Eigenschaften über dem Text eines Eintrags.
struct EntryProperties: View {
    @Environment(WorkspaceModel.self) private var model
    let entry: Page
    let databaseID: UUID

    var body: some View {
        if let database = model.page(databaseID)?.database {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(database.properties) { property in
                    HStack(spacing: 4) {
                        PropertyMenuButton(property: property, databaseID: databaseID, view: nil).frame(width: 160, alignment: .leading)
                        PropertyCell(database: database, property: property, entry: entry, placeholder: L("Leer"))
                    }
                    .frame(height: 32)
                }
                AddPropertyMenu(databaseID: databaseID) {
                    Label(L("Eigenschaft hinzufügen"), systemImage: "plus").font(.system(size: 13))
                }
                Divider().padding(.vertical, 10)
            }
        }
    }
}

struct AddPropertyMenu<Label: View>: View {
    @Environment(WorkspaceModel.self) private var model
    let databaseID: UUID
    @ViewBuilder let label: () -> Label

    var body: some View {
        Menu {
            ForEach(PropertyKind.basic, id: \.self) { kind in
                Button(kind.label, systemImage: kind.symbol) { model.addProperty(kind, to: databaseID) }
            }
            Divider()
            Menu(L("Verknüpfung mit"), systemImage: PropertyKind.relation.symbol) {
                ForEach(model.databases) { target in
                    Button(displayTitle(target.title)) { model.addRelation(to: target.id, in: databaseID) }
                }
            }
            let relations = model.page(databaseID)?.database?.properties.filter { $0.kind == .relation || $0.kind == .reverse } ?? []
            Menu(L("Auswertung von"), systemImage: PropertyKind.rollup.symbol) {
                ForEach(relations) { relation in
                    Button(relation.name) { model.addRollup(over: relation, to: databaseID) }
                }
            }
            .disabled(relations.isEmpty)
        } label: { label() }
            .menuStyle(.button).buttonStyle(HoverButtonStyle()).menuIndicator(.hidden).fixedSize()
            .foregroundStyle(.theme(Theme.secondaryText))
            .help(L("Eigenschaft hinzufügen"))
            .accessibilityLabel(L("Eigenschaft hinzufügen"))
    }
}

/// Spaltenkopf: Name, Typ, Reihenfolge und, in einer Tabelle, Sortierung und Sichtbarkeit.
struct PropertyMenuButton: View {
    @Environment(WorkspaceModel.self) private var model
    let property: DatabaseProperty
    let databaseID: UUID
    let view: SavedView?
    @State private var isPresented = false
    @State private var pendingKind: PropertyKind?

    var body: some View {
        Button { isPresented = true } label: {
            HStack(spacing: 6) {
                Image(systemName: property.kind.symbol).font(.system(size: 12)).frame(width: 16).accessibilityHidden(true)
                Text(verbatim: property.name.isEmpty ? L("Ohne Namen") : property.name).font(.system(size: 13)).lineLimit(1)
                if let sort = view?.sort, sort.propertyID == property.id {
                    Image(systemName: sort.ascending ? "arrow.up" : "arrow.down").font(.system(size: 10))
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(HoverButtonStyle(padding: 6))
        .foregroundStyle(.theme(Theme.secondaryText))
        .popover(isPresented: $isPresented, arrowEdge: .bottom) { menu }
        .alert(L("Typ ändern?"), isPresented: Binding { pendingKind != nil } set: { if !$0 { pendingKind = nil } }, presenting: pendingKind) { kind in
            Button(L("Ändern")) { model.convertProperty(property.id, to: kind, in: databaseID) }
            Button(L("Abbrechen"), role: .cancel) {}
        } message: { kind in
            let count = String(model.unconvertibleCount(property.id, to: kind, in: databaseID))
            Text(verbatim: L("Nicht umwandelbare Einträge: \(count). Sie erscheinen danach leer. Die alten Werte bleiben in den Dateien, ⌘Z stellt sie wieder her."))
        }
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField(L("Name"), text: Binding { property.name } set: { name in
                model.changeProperty(property.id, in: databaseID, .typing(.database)) { $0.name = name }
            })
            .textFieldStyle(.roundedBorder)
            .padding(.bottom, 6)
            if property.kind.isBasic {
                Picker(L("Typ"), selection: Binding { property.kind } set: { change(to: $0) }) {
                    ForEach(PropertyKind.basic, id: \.self) { Text(verbatim: $0.label).tag($0) }
                }
                .padding(.bottom, 6)
            } else if property.kind == .rollup {
                rollupPickers.padding(.bottom, 6)
            } else {
                let target = property.databaseID.flatMap(model.page).map { displayTitle($0.title) } ?? L("Seite nicht vorhanden")
                Text(verbatim: property.kind == .relation ? L("Verknüpft mit „\(target)“") : L("Gegenspalte zu „\(target)“"))
                    .font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText)).padding(.bottom, 6)
                if property.kind == .relation, let targetID = property.databaseID, model.page(targetID) != nil,
                   model.reverseColumn(of: property.id, in: databaseID) == nil {
                    action(L("Gegenspalte anzeigen"), PropertyKind.reverse.symbol) {
                        model.addReverse(ReverseOffer(databaseID: databaseID, relationID: property.id, targetID: targetID))
                    }
                }
            }
            if view != nil {
                action(L("Aufsteigend sortieren"), "arrow.up") { model.changeView(databaseID) { $0.sort = ViewSort(propertyID: property.id) } }
                action(L("Absteigend sortieren"), "arrow.down") {
                    model.changeView(databaseID) { $0.sort = ViewSort(propertyID: property.id, ascending: false) }
                }
                action(L("Ausblenden"), "eye.slash") { model.changeView(databaseID) { $0.hidden = ($0.hidden ?? []) + [property.id] } }
            }
            action(view == nil ? L("Nach oben") : L("Nach links"), view == nil ? "arrow.up" : "arrow.left") {
                model.changeDatabase(databaseID) { $0.moveProperty(property.id, by: -1) }
            }
            action(view == nil ? L("Nach unten") : L("Nach rechts"), view == nil ? "arrow.down" : "arrow.right") {
                model.changeDatabase(databaseID) { $0.moveProperty(property.id, by: 1) }
            }
            action(L("Eigenschaft löschen"), "trash") { model.removeProperty(property.id, from: databaseID) }
        }
        .padding(10)
        .frame(width: 240)
    }

    @ViewBuilder
    private var rollupPickers: some View {
        let relation = property.relationID.flatMap { model.page(databaseID)?.database?.property($0) }
        let columns = relation?.databaseID.flatMap(model.page)?.database?.properties.filter { $0.kind == .number } ?? []
        Text(verbatim: L("Über „\(relation?.name ?? "–")“")).font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText))
        Picker(L("Rechnung"), selection: Binding { property.function ?? .count } set: { function in
            model.changeProperty(property.id, in: databaseID) {
                $0.function = function
                if $0.columnID == nil { $0.columnID = columns.first?.id }
            }
        }) {
            ForEach(RollupFunction.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
        }
        if property.function != .count {
            if columns.isEmpty {
                Text(verbatim: L("Die verknüpfte Datenbank hat keine Zahlenspalte.")).font(.system(size: 12))
            } else {
                Picker(L("Spalte"), selection: Binding { property.columnID } set: { column in
                    model.changeProperty(property.id, in: databaseID) { $0.columnID = column }
                }) {
                    if !columns.contains(where: { $0.id == property.columnID }) { Text(verbatim: L("Auswählen")).tag(property.columnID) }
                    ForEach(columns) { Text(verbatim: $0.name).tag(Optional($0.id)) }
                }
            }
        }
    }

    private func change(to kind: PropertyKind) {
        guard kind != property.kind else { return }
        isPresented = false
        if model.unconvertibleCount(property.id, to: kind, in: databaseID) > 0 {
            pendingKind = kind
        } else {
            model.convertProperty(property.id, to: kind, in: databaseID)
        }
    }

    private func action(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button {
            isPresented = false
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 18).accessibilityHidden(true)
                Text(verbatim: title)
                Spacer()
            }
        }
        .buttonStyle(HoverButtonStyle())
    }
}
