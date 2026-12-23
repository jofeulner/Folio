import FolioCore
import SwiftUI

struct DatabaseScreen: View {
    let page: Page
    @Environment(WorkspaceModel.self) private var model

    var body: some View {
        if let database = page.database, let view = model.currentView(of: page.id) {
            let entries = model.entries(of: page.id)
            let rows = database.rows(entries, in: view, index: model.pageIndex)
            VStack(alignment: .leading, spacing: 0) {
                // The header stays in place so that the table can scroll in both directions and load rows lazily.
                PageCoverView(pageID: page.id, cover: page.cover, height: 110)
                VStack(alignment: .leading, spacing: 0) {
                    PageIconView(pageID: page.id, icon: page.icon, hasCover: page.cover != nil, isCompact: true)
                    PageNotices(pageID: page.id).padding(.bottom, 4)
                    PageTitleField(page: page).padding(.bottom, 8)
                    BacklinksView(pageID: page.id)
                    DatabaseToolbar(pageID: page.id, database: database, view: view)
                }
                .padding(.horizontal, Theme.gutter)
                Rectangle().fill(.theme(Theme.line)).frame(height: 1)
                Group {
                    switch view.layout {
                    case .table: DatabaseTable(pageID: page.id, database: database, view: view, rows: rows, total: entries.count)
                    case .list: DatabaseList(pageID: page.id, database: database, view: view, rows: rows, total: entries.count)
                    case .gallery: DatabaseGallery(pageID: page.id, database: database, view: view, rows: rows, total: entries.count)
                    case .board: DatabaseBoard(pageID: page.id, database: database, view: view, rows: rows)
                    case .calendar: DatabaseCalendar(pageID: page.id, database: database, view: view, rows: rows)
                    }
                }
                // Otherwise the note about a missing property does not fill the area and the header slips into the middle.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(.theme(Theme.page))
        }
    }
}

// MARK: Toolbar

private struct DatabaseToolbar: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView
    @State private var isFilterPresented = false
    @State private var isSortPresented = false
    @State private var renaming: SavedView?
    @State private var name = ""

    var body: some View {
        HStack(spacing: 4) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) { tabs }
                    .task(id: view.id) {
                        // A new tab has to be laid out first.
                        try? await Task.sleep(for: .milliseconds(30))
                        proxy.scrollTo(view.id)
                    }
            }
            Button { isFilterPresented = true } label: { tool(L("Filter"), "line.3.horizontal.decrease", isActive: view.filters?.isEmpty == false) }
                .buttonStyle(HoverButtonStyle())
                .popover(isPresented: $isFilterPresented, arrowEdge: .bottom) { FilterEditor(pageID: pageID, database: database, view: view) }
            Button { isSortPresented = true } label: { tool(L("Sortieren"), "arrow.up.arrow.down", isActive: !view.sorts.isEmpty) }
                .buttonStyle(HoverButtonStyle())
                .popover(isPresented: $isSortPresented, arrowEdge: .bottom) { SortEditor(pageID: pageID, database: database, view: view) }
            visibilityMenu
            Button { Task { await model.createEntry(in: pageID, opensEntry: opensNewEntry) } } label: {
                Text(verbatim: L("Neu")).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(.theme(Theme.accent), in: .rect(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help(L("Neuer Eintrag"))
            .accessibilityLabel(L("Neuer Eintrag"))
            templateMenu
        }
        .font(.system(size: 13))
        .foregroundStyle(.theme(Theme.secondaryText))
        .frame(height: 40)
        .alert(L("Ansicht umbenennen"), isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }, presenting: renaming) { target in
            TextField(L("Name"), text: $name)
            Button(L("Übernehmen")) {
                model.changeDatabase(pageID) { database in
                    if let index = database.views.firstIndex(where: { $0.id == target.id }), !name.isEmpty { database.views[index].name = name }
                }
            }
            Button(L("Abbrechen"), role: .cancel) {}
        }
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(database.views) { tab($0).id($0.id) }
            Menu {
                ForEach(SavedView.Layout.allCases, id: \.self) { layout in
                    Button(layout.label, systemImage: layout.symbol) { model.addView(layout, to: pageID) }
                }
            } label: { Image(systemName: "plus").frame(width: 16, height: 18) }
                .menuStyle(.button).buttonStyle(HoverButtonStyle()).menuIndicator(.hidden).fixedSize()
                .help(L("Ansicht hinzufügen"))
                .accessibilityLabel(L("Ansicht hinzufügen"))
        }
    }

    private var templateMenu: some View {
        let templates = model.templates(of: pageID)
        return Menu {
            if !templates.isEmpty {
                Section(L("Neuer Eintrag aus Vorlage")) {
                    ForEach(templates) { template in
                        Button(displayTitle(template.title)) { Task { await model.createPage(fromTemplate: template.id) } }
                    }
                }
                Menu(L("Vorlage bearbeiten")) {
                    ForEach(templates) { template in Button(displayTitle(template.title)) { model.select(template.id) } }
                }
            }
            Button(L("Neue Vorlage"), systemImage: "plus") { Task { await model.createTemplate(in: pageID) } }
        } label: { Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).frame(width: 16, height: 18) }
            .menuStyle(.button).buttonStyle(HoverButtonStyle()).menuIndicator(.hidden).fixedSize()
            .disabled(model.isDuplicating)
            .help(L("Vorlagen"))
            .accessibilityLabel(L("Vorlagen"))
    }

    /// Only the table and a calendar with a date property have a field for the title.
    private var opensNewEntry: Bool {
        switch view.layout {
        case .table: false
        case .calendar: database.dateProperty(of: view) == nil
        case .list, .board, .gallery: true
        }
    }

    private func tab(_ item: SavedView) -> some View {
        Button {
            model.commitCell()
            model.selectedViews[pageID] = item.id
        } label: {
            Label(item.name.isEmpty ? item.layout.label : item.name, systemImage: item.layout.symbol)
                .fontWeight(item.id == view.id ? .semibold : .regular)
                .foregroundStyle(.theme(item.id == view.id ? Theme.text : Theme.secondaryText))
        }
        .buttonStyle(HoverButtonStyle(isSelected: item.id == view.id, padding: 6))
        .accessibilityAddTraits(item.id == view.id ? .isSelected : [])
        .contextMenu {
            Button(L("Umbenennen")) {
                name = item.name
                renaming = item
            }
            Button(L("Ansicht löschen"), role: .destructive) { model.removeView(item.id, from: pageID) }.disabled(database.views.count == 1)
        }
    }

    private func tool(_ title: String, _ symbol: String, isActive: Bool = false) -> some View {
        Label(title, systemImage: symbol).foregroundStyle(.theme(isActive ? Theme.accent : Theme.secondaryText)).fixedSize()
    }

    private var visibilityMenu: some View {
        Menu {
            Section(L("Sichtbare Eigenschaften")) {
                ForEach(database.properties) { property in
                    Toggle(property.name, isOn: Binding { !(view.hidden ?? []).contains(property.id) } set: { isVisible in
                        model.changeView(pageID) {
                            $0.hidden = ($0.hidden ?? []).filter { $0 != property.id } + (isVisible ? [] : [property.id])
                        }
                    })
                }
            }
            if view.layout == .calendar {
                Section(L("Datum aus")) {
                    ForEach(database.properties.filter { $0.kind == .date }) { property in
                        Toggle(property.name, isOn: Binding { database.dateProperty(of: view)?.id == property.id } set: { _ in
                            model.changeView(pageID) { $0.dateBy = property.id }
                        })
                    }
                }
            }
            if view.layout == .board {
                Section(L("Gruppieren nach")) {
                    ForEach(database.properties.filter { $0.kind == .select }) { property in
                        Toggle(property.name, isOn: Binding { database.groupProperty(of: view)?.id == property.id } set: { _ in
                            model.changeView(pageID) { $0.groupBy = property.id }
                        })
                    }
                }
            }
        } label: { tool(L("Eigenschaften"), "eye") }
            .menuStyle(.button).buttonStyle(HoverButtonStyle()).menuIndicator(.hidden).fixedSize()
    }
}

struct SortEditor: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if view.sorts.isEmpty {
                Text(verbatim: L("Eigene Reihenfolge")).foregroundStyle(.theme(Theme.secondaryText))
            }
            ForEach(Array(view.sorts.enumerated()), id: \.offset) { row($0.offset, $0.element) }
            if let next = unused.first {
                Button(L("Sortierung hinzufügen"), systemImage: "plus") {
                    model.changeView(pageID) { $0.sorts.append(ViewSort(propertyID: next)) }
                }
                .buttonStyle(HoverButtonStyle())
            }
            if view.sorts.count > 1 {
                Text(verbatim: L("Bei gleichen Werten entscheidet die nächste Zeile.")).font(.caption).foregroundStyle(.theme(Theme.secondaryText))
            }
        }
        .padding(14)
        .frame(width: 400, alignment: .leading)
    }

    /// The title is nil.
    private var unused: [UUID?] {
        ([nil] + database.properties.map { Optional($0.id) }).filter { id in !view.sorts.contains { $0.propertyID == id } }
    }

    private func change(_ index: Int, _ body: (inout ViewSort) -> Void) {
        model.changeView(pageID) { view in
            if view.sorts.indices.contains(index) { body(&view.sorts[index]) }
        }
    }

    private func row(_ index: Int, _ sort: ViewSort) -> some View {
        HStack(spacing: 6) {
            Picker(L("Eigenschaft"), selection: Binding { sort.propertyID } set: { id in change(index) { $0.propertyID = id } }) {
                if sort.propertyID == nil || unused.contains(nil) { Text(verbatim: L("Name")).tag(UUID?.none) }
                ForEach(database.properties.filter { $0.id == sort.propertyID || unused.contains($0.id) }) {
                    Text(verbatim: $0.name).tag(Optional($0.id))
                }
            }
            .frame(width: 160)
            Picker(L("Reihenfolge"), selection: Binding { sort.ascending } set: { ascending in change(index) { $0.ascending = ascending } }) {
                Text(verbatim: L("Aufsteigend")).tag(true)
                Text(verbatim: L("Absteigend")).tag(false)
            }
            .frame(width: 130)
            Spacer(minLength: 0)
            if index > 0 {
                Button { model.changeView(pageID) { if $0.sorts.indices.contains(index) { $0.sorts.swapAt(index, index - 1) } } } label: {
                    Image(systemName: "arrow.up")
                }
                .buttonStyle(HoverButtonStyle())
                .help(L("Nach oben"))
                .accessibilityLabel(L("Nach oben"))
            }
            Button { model.changeView(pageID) { if $0.sorts.indices.contains(index) { $0.sorts.remove(at: index) } } } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(HoverButtonStyle())
            .accessibilityLabel(L("Sortierung entfernen"))
        }
        .labelsHidden()
    }
}

struct FilterEditor: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if (view.filters ?? []).isEmpty {
                Text(verbatim: L("Kein Filter aktiv.")).foregroundStyle(.theme(Theme.secondaryText))
            }
            if (view.filters ?? []).count > 1 {
                Picker(L("Treffer"), selection: Binding { view.matchAny == true } set: { any in
                    model.changeView(pageID) { $0.matchAny = any ? true : nil }
                }) {
                    Text(verbatim: L("Alle Bedingungen")).tag(false)
                    Text(verbatim: L("Eine Bedingung genügt")).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            ForEach(view.filters ?? [], content: row)
            Button(L("Filter hinzufügen"), systemImage: "plus") {
                let first = database.properties.first
                let condition = FilterCondition.available(for: first?.kind ?? .text)[0]
                model.changeView(pageID) { $0.filters = ($0.filters ?? []) + [ViewFilter(propertyID: first?.id, condition: condition)] }
            }
            .buttonStyle(HoverButtonStyle())
        }
        .padding(14)
        .frame(width: 520, alignment: .leading)
    }

    private func change(_ id: UUID, _ kind: PageHistory.Change = .step, _ body: (inout ViewFilter) -> Void) {
        model.changeView(pageID, kind) { view in
            if let index = view.filters?.firstIndex(where: { $0.id == id }) { body(&view.filters![index]) }
        }
    }

    private func row(_ filter: ViewFilter) -> some View {
        let property = filter.propertyID.flatMap(database.property)
        let kind = property?.kind ?? .text
        return HStack(spacing: 6) {
            Picker(L("Eigenschaft"), selection: Binding { filter.propertyID } set: { id in
                let kind = id.flatMap(database.property)?.kind ?? .text
                change(filter.id) {
                    $0.propertyID = id
                    $0.condition = FilterCondition.available(for: kind)[0]
                    $0.value = nil
                }
            }) {
                Text(verbatim: L("Name")).tag(UUID?.none)
                ForEach(database.properties) { Text(verbatim: $0.name).tag(Optional($0.id)) }
            }
            .frame(width: 140)
            Picker(L("Bedingung"), selection: Binding { filter.condition } set: { condition in change(filter.id) { $0.condition = condition } }) {
                ForEach(FilterCondition.available(for: kind), id: \.self) { Text(verbatim: $0.label(for: kind)).tag($0) }
            }
            .frame(width: 130)
            if filter.condition.needsValue { value(filter, kind, property) }
            Spacer(minLength: 0)
            Button {
                model.changeView(pageID) {
                    $0.filters?.removeAll { $0.id == filter.id }
                    if ($0.filters ?? []).count < 2 { $0.matchAny = nil }
                }
            } label: { Image(systemName: "xmark") }
                .buttonStyle(HoverButtonStyle())
                .accessibilityLabel(L("Filter entfernen"))
        }
        .labelsHidden()
    }

    @ViewBuilder
    private func value(_ filter: ViewFilter, _ kind: PropertyKind, _ property: DatabaseProperty?) -> some View {
        switch kind {
        case .relation, .reverse:
            Picker(L("Wert"), selection: Binding { () -> UUID? in
                if case .select(let id) = filter.value { return id }
                return nil
            } set: { id in change(filter.id) { $0.value = id.map(PropertyValue.select) } }) {
                Text(verbatim: L("Auswählen")).tag(UUID?.none)
                ForEach(property?.databaseID.map(model.pageIndex.entries) ?? []) { Text(verbatim: displayTitle($0.title)).tag(Optional($0.id)) }
            }
        case .select, .multiSelect:
            Picker(L("Wert"), selection: Binding { () -> UUID? in
                if case .select(let id) = filter.value { return id }
                return nil
            } set: { id in change(filter.id) { $0.value = id.map(PropertyValue.select) } }) {
                Text(verbatim: L("Auswählen")).tag(UUID?.none)
                ForEach(property?.options ?? []) { Text(verbatim: $0.name).tag(Optional($0.id)) }
            }
        case .date:
            let day: CalendarDay? = if case .date(let day) = filter.value { day } else { nil }
            if let day {
                DatePicker(L("Wert"), selection: Binding { day.date() } set: { date in
                    change(filter.id) { $0.value = .date(CalendarDay(date)) }
                }, displayedComponents: .date)
            } else {
                Button(L("Datum wählen")) { change(filter.id) { $0.value = .date(CalendarDay(Date())) } }
            }
        case .number, .rollup:
            NumberFilterField(value: filter.value) { value in change(filter.id, .typing(.database)) { $0.value = value } }
        case .text, .url, .checkbox:
            TextField(L("Wert"), text: Binding { () -> String in
                if case .text(let text) = filter.value { return text }
                return ""
            } set: { text in change(filter.id, .typing(.database)) { $0.value = .text(text) } })
                .accessibilityLabel(L("Wert"))
        }
    }
}

/// Separate intermediate state so that "1," does not immediately become "1" while typing.
private struct NumberFilterField: View {
    let value: PropertyValue?
    let onChange: (PropertyValue?) -> Void
    @State private var text = ""

    var body: some View {
        TextField(L("Wert"), text: $text)
            .accessibilityLabel(L("Wert"))
            .onAppear { if case .number(let number) = value { text = Database.format(number) } }
            .onChange(of: text) { onChange(PropertyValue.parseNumber(text).map(PropertyValue.number)) }
    }
}

// MARK: Table

private struct DatabaseTable: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView
    let rows: [Page]
    let total: Int
    /// Width while dragging; it is only saved on release.
    @State private var resizing: (key: String, width: Double)?

    private static let rowHeight: CGFloat = 34
    private static let addColumnWidth: CGFloat = 60
    private var columns: [DatabaseProperty] { database.properties.filter { !(view.hidden ?? []).contains($0.id) } }

    private func width(_ key: String) -> CGFloat {
        let stored = resizing?.key == key ? resizing?.width : view.widths?[key]
        return min(max(stored ?? (key == SavedView.titleColumn ? 280 : 180), 80), 900)
    }

    var body: some View {
        let width = width(SavedView.titleColumn) + columns.reduce(0) { $0 + self.width($1.id.uuidString) }
            + Self.addColumnWidth + 2 * Theme.gutter
        GeometryReader { geometry in
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    Section {
                        ForEach(rows, content: row)
                        footer
                        totals
                    } header: { header }
                }
                .frame(width: max(width, geometry.size.width), alignment: .topLeading)
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Label(L("Name"), systemImage: "textformat")
                .font(.system(size: 13))
                .foregroundStyle(.theme(Theme.secondaryText))
                .padding(.horizontal, 8)
                .frame(width: width(SavedView.titleColumn), height: Self.rowHeight, alignment: .leading)
                .overlay(alignment: .trailing) { resizer(SavedView.titleColumn) }
            ForEach(columns) { property in
                PropertyMenuButton(property: property, databaseID: pageID, view: view)
                    .frame(width: width(property.id.uuidString), height: Self.rowHeight)
                    .overlay(alignment: .trailing) { resizer(property.id.uuidString) }
            }
            AddPropertyMenu(databaseID: pageID) { Image(systemName: "plus").frame(width: 18, height: 18) }
                .frame(width: Self.addColumnWidth)
        }
        .padding(.horizontal, Theme.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.theme(Theme.page))
        .overlay(alignment: .bottom) { line.padding(.horizontal, Theme.gutter) }
    }

    private var line: some View { Rectangle().fill(.theme(Theme.line)).frame(height: 1) }

    private func resizer(_ key: String) -> some View {
        Rectangle().fill(.theme(Theme.line)).frame(width: 1)
            .padding(.leading, 6)
            .contentShape(.rect)
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = view.widths?[key] ?? (key == SavedView.titleColumn ? 280 : 180)
                        resizing = (key, start + value.translation.width)
                    }
                    .onEnded { _ in
                        let final = Double(width(key))
                        model.changeView(pageID) { $0.widths = ($0.widths ?? [:]).merging([key: final]) { $1 } }
                        resizing = nil
                    }
            )
            .accessibilityHidden(true)
    }

    private func row(_ entry: Page) -> some View {
        HStack(spacing: 0) {
            TitleCell(entry: entry)
                .frame(width: width(SavedView.titleColumn), height: Self.rowHeight)
                .overlay(alignment: .trailing) { Rectangle().fill(.theme(Theme.line)).frame(width: 1) }
            ForEach(columns) { property in
                PropertyCell(database: database, property: property, entry: entry)
                    .frame(width: width(property.id.uuidString), height: Self.rowHeight)
                    .overlay(alignment: .trailing) { Rectangle().fill(.theme(Theme.line)).frame(width: 1) }
            }
        }
        .overlay(alignment: .bottom) { line }
        .contextMenu { PageActions(pageID: entry.id) }
        .padding(.horizontal, Theme.gutter)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button { Task { await model.createEntry(in: pageID) } } label: {
                Label(L("Neuer Eintrag"), systemImage: "plus").font(.system(size: 13)).padding(.horizontal, 4)
            }
            .buttonStyle(HoverButtonStyle())
            Text(verbatim: rows.count == total ? L("Anzahl: \(String(total))") : L("Angezeigt: \(String(rows.count)) von \(String(total))"))
                .font(.system(size: 12))
        }
        .foregroundStyle(.theme(Theme.secondaryText))
        .frame(height: Self.rowHeight)
        .padding(.horizontal, Theme.gutter)
    }

    private var totals: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: width(SavedView.titleColumn), height: Self.rowHeight)
            ForEach(columns) { property in
                TotalCell(pageID: pageID, database: database, view: view, property: property, rows: rows)
                    .frame(width: width(property.id.uuidString), height: Self.rowHeight)
            }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.bottom, 40)
    }
}

/// Calculation below a column. Without one, the offer only appears on hover.
private struct TotalCell: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView
    let property: DatabaseProperty
    let rows: [Page]
    @State private var isHovering = false

    private var chosen: ColumnTotal? {
        view.totals?[property.id.uuidString].flatMap { ColumnTotal.available(for: property.kind).contains($0) ? $0 : nil }
    }

    private func text(_ total: ColumnTotal) -> String {
        let value = database.total(total, of: property, in: rows, index: model.pageIndex)
        // Averages rarely end after a few digits.
        return total.label + " " + (value.map { Database.format(total == .average ? ($0 * 100).rounded() / 100 : $0) } ?? "–")
    }

    var body: some View {
        let result = chosen.map(text)
        Menu {
            Picker(L("Berechnung"), selection: Binding { chosen } set: { total in
                model.changeView(pageID) { $0.setTotal(total, for: property.id) }
            }) {
                Text(verbatim: L("Keine")).tag(ColumnTotal?.none)
                ForEach(ColumnTotal.available(for: property.kind), id: \.self) { Text(verbatim: $0.label).tag(Optional($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(verbatim: result ?? L("Berechnen"))
                .font(.system(size: 12))
                .lineLimit(1)
                .foregroundStyle(.theme(Theme.secondaryText))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .opacity(result != nil || isHovering ? 1 : 0.01)
        .onHover { isHovering = $0 }
        .help(result ?? L("Berechnen"))
        .accessibilityLabel(L("Berechnung für \(property.name)"))
        .accessibilityValue(result ?? L("Keine"))
    }
}

private struct TitleCell: View {
    @Environment(WorkspaceModel.self) private var model
    let entry: Page
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 4) {
            if entry.icon != nil || entry.database != nil { PageIcon(icon: entry.icon, isDatabase: entry.database != nil, size: 14) }
            if model.cellEdit?.pageID == entry.id, model.cellEdit?.propertyID == nil {
                CellTextField(entryID: entry.id, propertyID: nil, label: L("Name"))
            } else {
                Button { model.beginEdit(entry.id, property: nil) } label: {
                    Text(verbatim: displayTitle(entry.title))
                        .fontWeight(.medium)
                        .foregroundStyle(.theme(entry.title.isEmpty ? Theme.placeholder : Theme.text))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                Button { model.select(entry.id) } label: {
                    Label(L("Öffnen"), systemImage: "arrow.up.left.and.arrow.down.right").font(.system(size: 11)).fixedSize()
                }
                .buttonStyle(HoverButtonStyle())
                .foregroundStyle(.theme(Theme.secondaryText))
                // Not quite 0 so that VoiceOver finds the button.
                .opacity(isHovering ? 1 : 0.01)
                .accessibilityLabel(L("\(displayTitle(entry.title)) öffnen"))
            }
        }
        .font(.system(size: 14))
        .padding(.horizontal, 8)
        .onHover { isHovering = $0 }
    }
}

// MARK: Board

private struct DatabaseBoard: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView
    let rows: [Page]

    var body: some View {
        if let property = database.groupProperty(of: view) {
            GeometryReader { geometry in
                ScrollView([.horizontal, .vertical]) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(database.groups(rows, by: property), id: \.option?.id) { group in
                            BoardColumn(pageID: pageID, database: database, view: view, property: property, option: group.option, entries: group.entries)
                        }
                    }
                    .padding(.horizontal, Theme.gutter)
                    .padding(.vertical, 14)
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .topLeading)
                }
            }
        } else {
            ContentUnavailableView {
                Label(L("Das Board braucht eine Auswahl"), systemImage: "rectangle.split.3x1")
            } description: {
                Text(verbatim: L("Lege eine Eigenschaft vom Typ „Auswahl“ an. Jeder Wert wird zu einer Spalte."))
            } actions: {
                Button(L("Auswahl anlegen")) { model.addProperty(.select, to: pageID) }
            }
        }
    }
}

private struct BoardColumn: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView
    let property: DatabaseProperty
    let option: SelectOption?
    let entries: [Page]
    @State private var isTargeted = false

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let option { OptionChip(option: option) } else { Text(verbatim: L("Ohne Wert")).font(.system(size: 13)) }
                Text(verbatim: String(entries.count)).font(.system(size: 13)).foregroundStyle(.theme(Theme.secondaryText))
            }
            .frame(height: 24)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(entries) { entry in
                BoardCard(pageID: pageID, database: database, view: view, property: property, option: option, entry: entry)
            }
            Button {
                Task {
                    await model.createEntry(in: pageID, values: option.map { [property.id: .select($0.id)] } ?? [:], opensEntry: true)
                }
            } label: {
                Label(L("Neuer Eintrag"), systemImage: "plus").font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(HoverButtonStyle(padding: 6))
            .foregroundStyle(.theme(Theme.secondaryText))
        }
        .padding(8)
        .frame(width: 270, alignment: .topLeading)
        .background(.theme(isTargeted ? Theme.background(.blue) : Theme.sidebar), in: .rect(cornerRadius: 8))
        .onDrop(of: [.plainText], delegate: CardDrop(model: model, pageID: pageID, option: option?.id, target: nil, isTargeted: $isTargeted))
    }
}

private struct BoardCard: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView
    let property: DatabaseProperty
    let option: SelectOption?
    let entry: Page
    @State private var isTargeted = false
    @State private var isHovering = false

    private var details: [DatabaseProperty] {
        database.properties.filter {
            $0.id != property.id && !(view.hidden ?? []).contains($0.id) && database.value(of: $0, in: entry, index: model.pageIndex) != nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 4) {
                if entry.icon != nil { PageIcon(icon: entry.icon, size: 14) }
                Text(verbatim: displayTitle(entry.title)).font(.system(size: 14, weight: .medium)).lineLimit(3)
            }
            ForEach(details) { PropertyValueLabel(database: database, property: $0, entry: entry) }
        }
        .foregroundStyle(.theme(Theme.text))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.theme(isHovering ? Theme.hover : Theme.popup), in: .rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).stroke(.theme(Theme.line)) }
        .overlay(alignment: .top) { if isTargeted { Rectangle().fill(.theme(Theme.accent)).frame(height: 3).offset(y: -5) } }
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .onTapGesture { model.select(entry.id) }
        .contextMenu {
            Menu(L("Verschieben nach")) {
                Button(L("Ohne Wert")) { model.moveCard(entry.id, to: nil, in: pageID) }
                ForEach(property.options ?? []) { option in Button(option.name) { model.moveCard(entry.id, to: option.id, in: pageID) } }
            }
            Divider()
            PageActions(pageID: entry.id)
        }
        .onDrag {
            model.dragged = .page(entry.id)
            return NSItemProvider(object: displayTitle(entry.title) as NSString)
        }
        .onDrop(of: [.plainText], delegate: CardDrop(model: model, pageID: pageID, option: option?.id, target: entry.id, isTargeted: $isTargeted))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.select(entry.id) }
    }
}

private struct CardDrop: DropDelegate {
    let model: WorkspaceModel
    let pageID: UUID
    let option: UUID?
    let target: UUID?
    @Binding var isTargeted: Bool

    private var card: UUID? {
        guard case .page(let id) = model.dragged, model.page(id)?.parentID == pageID else { return nil }
        return id
    }

    func validateDrop(info: DropInfo) -> Bool { card != nil }
    func dropEntered(info: DropInfo) { isTargeted = true }
    func dropExited(info: DropInfo) { isTargeted = false }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        guard let card else { return false }
        model.dragged = nil
        model.moveCard(card, to: option, before: target, in: pageID)
        return true
    }
}
