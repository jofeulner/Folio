import FolioCore
import SwiftUI

/// Month view. Each entry appears on the day of its date property.
struct DatabaseCalendar: View {
    fileprivate static let chipHeight: CGFloat = 22
    private static let minimumWeekHeight: CGFloat = 100

    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView
    let rows: [Page]

    var body: some View {
        if let property = database.dateProperty(of: view) {
            let today = CalendarDay(Date())
            let month = model.calendarMonths[view.id] ?? CalendarMonth(today)
            let (dated, undated) = database.days(rows, by: property)
            VStack(alignment: .leading, spacing: 0) {
                header(month, today)
                HStack(alignment: .top, spacing: 12) {
                    grid(month, today, dated)
                    if !undated.isEmpty { UndatedList(pageID: pageID, database: database, view: view, entries: undated) }
                }
                .padding(.bottom, 12)
            }
            .padding(.horizontal, Theme.gutter)
        } else {
            ContentUnavailableView {
                Label(L("Der Kalender braucht ein Datum"), systemImage: "calendar")
            } description: {
                Text(verbatim: L("Lege eine Eigenschaft vom Typ „Datum“ an. Sie bestimmt, wo ein Eintrag steht."))
            } actions: {
                Button(L("Datum anlegen")) { model.addProperty(.date, to: pageID) }
            }
        }
    }

    private func header(_ month: CalendarMonth, _ today: CalendarDay) -> some View {
        HStack(spacing: 2) {
            Text(verbatim: Self.format(month.firstDay, .dateTime.month(.wide).year()))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.theme(Theme.text))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            step("chevron.left", L("Voriger Monat")) { month.adding(-1) }
            Button { model.calendarMonths[view.id] = nil } label: { Text(verbatim: L("Heute")).font(.system(size: 13)) }
                .buttonStyle(HoverButtonStyle())
            step("chevron.right", L("Nächster Monat")) { month.adding(1) }
        }
        .foregroundStyle(.theme(Theme.secondaryText))
        .frame(height: 44)
    }

    private func step(_ symbol: String, _ label: String, _ target: @escaping () -> CalendarMonth) -> some View {
        Button { model.calendarMonths[view.id] = target() } label: { Image(systemName: symbol).font(.system(size: 12)).frame(width: 18, height: 18) }
            .buttonStyle(HoverButtonStyle())
            .help(label)
            .accessibilityLabel(label)
    }

    fileprivate static func format(_ day: CalendarDay, _ style: Date.FormatStyle) -> String {
        var style = style
        style.calendar = Calendar(identifier: .gregorian)
        return day.date().formatted(style)
    }

    private func grid(_ month: CalendarMonth, _ today: CalendarDay, _ dated: [CalendarDay: [Page]]) -> some View {
        let first = Calendar.current.firstWeekday
        let weeks = month.weeks(firstWeekday: first)
        let names = Calendar.current.shortStandaloneWeekdaySymbols
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { Text(verbatim: names[(first - 1 + $0) % 7]).frame(maxWidth: .infinity) }
            }
            .font(.system(size: 12))
            .foregroundStyle(.theme(Theme.secondaryText))
            .frame(height: 24)
            .accessibilityHidden(true)
            GeometryReader { geometry in
                let height = max(Self.minimumWeekHeight, (geometry.size.height / CGFloat(weeks.count)).rounded(.down))
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                            HStack(spacing: 0) {
                                ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                                    Group {
                                        if let day {
                                            DayCell(
                                                pageID: pageID, database: database, view: view, day: day, height: height,
                                                isInMonth: month.contains(day), isToday: day == today, entries: dated[day] ?? []
                                            )
                                        } else {
                                            Color.clear
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .overlay(alignment: .trailing) { Rectangle().fill(.theme(Theme.line)).frame(width: 1) }
                                }
                            }
                            .frame(height: height)
                            .overlay(alignment: .bottom) { Rectangle().fill(.theme(Theme.line)).frame(height: 1) }
                        }
                    }
                    .id(month)
                    .overlay(alignment: .top) { Rectangle().fill(.theme(Theme.line)).frame(height: 1) }
                    .overlay(alignment: .leading) { Rectangle().fill(.theme(Theme.line)).frame(width: 1) }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

private struct DayCell: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView
    let day: CalendarDay
    let height: CGFloat
    let isInMonth: Bool
    let isToday: Bool
    let entries: [Page]
    @State private var isTargeted = false
    @State private var isHovering = false
    @State private var showsAll = false

    var body: some View {
        let label = DatabaseCalendar.format(day, .dateTime.weekday(.wide).day().month(.wide).year())
        let room = max(Int((height - 28) / (DatabaseCalendar.chipHeight + 2)), 1)
        let shown = entries.count > room ? max(room - 1, 1) : entries.count
        // The buttons for creating lie beside the entries rather than behind them, so that a click is unambiguous.
        VStack(alignment: .leading, spacing: 2) {
            Button(action: create) {
                HStack {
                    Image(systemName: "plus").font(.system(size: 11)).foregroundStyle(.theme(Theme.secondaryText)).opacity(isHovering ? 1 : 0)
                    Spacer()
                    Text(verbatim: String(day.day))
                        .font(.system(size: 13, weight: isToday ? .semibold : .regular))
                        .foregroundStyle(isToday ? Color.white : .theme(isInMonth ? Theme.text : Theme.placeholder))
                        .frame(minWidth: 22, minHeight: 22)
                        .background(isToday ? .theme(Theme.accent) : Color.clear, in: .circle)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityLabel(L("Neuer Eintrag am \(label)"))
            ForEach(entries.editedFirst(model.cellEdit?.pageID).prefix(shown)) {
                CalendarChip(pageID: pageID, database: database, view: view, entry: $0)
            }
            if entries.count > shown {
                Button { showsAll = true } label: {
                    Text(verbatim: L("\(String(entries.count - shown)) weitere")).font(.system(size: 12))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(HoverButtonStyle(padding: 2))
                .foregroundStyle(.theme(Theme.secondaryText))
                .popover(isPresented: $showsAll) { all(label) }
            }
            Button(action: create) { Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect) }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityHidden(true)
        }
        .padding(4)
        .frame(height: height, alignment: .top)
        .background(.theme(isTargeted ? Theme.background(.blue) : (isInMonth ? Theme.page : Theme.sidebar)))
        .clipped()
        .onHover { isHovering = $0 }
        .onDrop(of: [.plainText], delegate: DayDrop(model: model, pageID: pageID, day: day, isTargeted: $isTargeted))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func create() { Task { await model.createEntry(on: day, in: pageID) } }

    private func all(_ label: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: label).font(.headline)
            ScrollView {
                LazyVStack(spacing: 3) { ForEach(entries) { CalendarChip(pageID: pageID, database: database, view: view, entry: $0) } }
            }
            .frame(maxHeight: 320)
        }
        .padding(12)
        .frame(width: 260)
    }
}

private struct CalendarChip: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView
    let entry: Page
    @State private var isHovering = false

    private var visible: [DatabaseProperty] { database.properties.filter { !(view.hidden ?? []).contains($0.id) } }

    /// Color of the first visible select value.
    private var color: BlockColor? {
        for property in visible where property.kind == .select {
            if case .select(let id) = database.value(of: property, in: entry) { return property.option(id)?.color }
        }
        return nil
    }

    private var details: String {
        ([displayTitle(entry.title)] + visible.compactMap { property in
            let text = database.text(of: property, in: entry, index: model.pageIndex)
            return text.isEmpty ? nil : "\(property.name): \(text)"
        }).joined(separator: "\n")
    }

    var body: some View {
        Group {
            if model.cellEdit?.pageID == entry.id, model.cellEdit?.propertyID == nil {
                CellTextField(entryID: entry.id, propertyID: nil, label: L("Name"))
                    .chipStyle(.theme(Theme.popup), line: .theme(Theme.accent))
            } else {
                HStack(spacing: 4) {
                    if entry.icon != nil { PageIcon(icon: entry.icon, size: 11) }
                    Text(verbatim: displayTitle(entry.title)).lineLimit(1)
                }
                .chipStyle(.theme(isHovering ? Theme.hover : color.map(Theme.background) ?? Theme.popup), line: .theme(Theme.line))
                .onHover { isHovering = $0 }
                .onTapGesture {
                    model.commitCell()
                    model.select(entry.id)
                }
                .help(details)
                .contextMenu {
                    Button(L("Umbenennen")) { model.beginEdit(entry.id, property: nil) }
                    Button(L("Auf heute setzen")) { model.moveToDay(entry.id, CalendarDay(Date()), in: pageID) }
                    if let property = database.dateProperty(of: view), database.value(of: property, in: entry) != nil {
                        Button(L("Datum entfernen")) { model.moveToDay(entry.id, nil, in: pageID) }
                    }
                    Divider()
                    PageActions(pageID: entry.id)
                }
                .onDrag {
                    model.dragged = .page(entry.id)
                    return NSItemProvider(object: displayTitle(entry.title) as NSString)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.select(entry.id) }
            }
        }
    }
}

private extension [Page] {
    /// The entry being named comes first so that its text field is always visible.
    func editedFirst(_ id: UUID?) -> [Page] {
        guard let id, let index = firstIndex(where: { $0.id == id }) else { return self }
        return [self[index]] + self[..<index] + self[(index + 1)...]
    }
}

private extension View {
    func chipStyle(_ fill: Color, line: Color) -> some View {
        font(.system(size: 12, weight: .medium))
            .foregroundStyle(.theme(Theme.text))
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: DatabaseCalendar.chipHeight)
            .background(fill, in: .rect(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).stroke(line) }
            .contentShape(.rect)
    }
}

/// Entries without a date, so that they do not vanish from the calendar. An entry dragged here loses its date.
private struct UndatedList: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let database: Database
    let view: SavedView
    let entries: [Page]
    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: L("Ohne Datum: \(String(entries.count))"))
                .font(.system(size: 12))
                .foregroundStyle(.theme(Theme.secondaryText))
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(entries.editedFirst(model.cellEdit?.pageID)) { CalendarChip(pageID: pageID, database: database, view: view, entry: $0) }
                }
                .padding(1)
            }
        }
        .padding(8)
        .frame(width: 180)
        .background(.theme(isTargeted ? Theme.background(.blue) : Theme.sidebar), in: .rect(cornerRadius: 8))
        .onDrop(of: [.plainText], delegate: DayDrop(model: model, pageID: pageID, day: nil, isTargeted: $isTargeted))
    }
}

private struct DayDrop: DropDelegate {
    let model: WorkspaceModel
    let pageID: UUID
    let day: CalendarDay?
    @Binding var isTargeted: Bool

    private var entry: UUID? {
        guard case .page(let id) = model.dragged, model.page(id)?.parentID == pageID else { return nil }
        return id
    }

    func validateDrop(info: DropInfo) -> Bool { entry != nil }
    func dropEntered(info: DropInfo) { isTargeted = true }
    func dropExited(info: DropInfo) { isTargeted = false }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        guard let entry else { return false }
        model.dragged = nil
        model.moveToDay(entry, day, in: pageID)
        return true
    }
}
