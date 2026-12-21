import Foundation

public enum PropertyKind: String, Codable, Sendable, CaseIterable {
    case text, number, select, multiSelect, date, checkbox, url
    /// Einträge einer Datenbank, gespeichert im verknüpfenden Eintrag.
    case relation
    /// Berechnet: Einträge, die über eine Verknüpfung hierher zeigen.
    case reverse
    /// Berechnet: Zahl über die Einträge einer Verknüpfung.
    case rollup

    /// Typen, die sich ineinander umwandeln lassen.
    public static let basic: [PropertyKind] = [.text, .number, .select, .multiSelect, .date, .checkbox, .url]
    public var isBasic: Bool { Self.basic.contains(self) }
}

/// Kalendertag ohne Uhrzeit und Zeitzone, damit er auf jedem Mac derselbe bleibt.
public struct CalendarDay: Hashable, Comparable, Sendable {
    public let year: Int, month: Int, day: Int

    public init?(year: Int, month: Int, day: Int) {
        let parts = DateComponents(year: year, month: month, day: day)
        guard (1...9999).contains(year), parts.isValidDate(in: Calendar(identifier: .gregorian)) else { return nil }
        (self.year, self.month, self.day) = (year, month, day)
    }

    /// Liest 2026-12-21 und 21.12.2026.
    public init?(_ text: String) {
        let iso = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        let german = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        if iso.count == 3, let year = iso[0], let month = iso[1], let day = iso[2] {
            self.init(year: year, month: month, day: day)
        } else if german.count == 3, let day = german[0], let month = german[1], let year = german[2] {
            self.init(year: year, month: month, day: day)
        } else {
            return nil
        }
    }

    public init(_ date: Date, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        (year, month, day) = (parts.year!, parts.month!, parts.day!)
    }

    /// Mittag, damit eine Zeitumstellung den Tag nicht verschiebt.
    public func date(timeZone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    public var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public static func < (left: Self, right: Self) -> Bool {
        (left.year, left.month, left.day) < (right.year, right.month, right.day)
    }
}

/// Monat des gregorianischen Kalenders, passend zu CalendarDay.
public struct CalendarMonth: Hashable, Sendable {
    public let year: Int, month: Int

    public init(_ day: CalendarDay) { (year, month) = (day.year, day.month) }

    private init(index: Int) { (year, month) = (index / 12, index % 12 + 1) }

    /// Bleibt innerhalb der Jahre 1 bis 9999, die ein Datum haben kann.
    public func adding(_ months: Int) -> CalendarMonth {
        CalendarMonth(index: min(max(year * 12 + month - 1 + months, 12), 9999 * 12 + 11))
    }

    public func contains(_ day: CalendarDay) -> Bool { day.year == year && day.month == month }
    public var firstDay: CalendarDay { CalendarDay(year: year, month: month, day: 1)! }

    /// Volle Wochen mit den Randtagen der Nachbarmonate. firstWeekday wie bei Calendar, 1 ist Sonntag.
    /// nil steht für Tage außerhalb der gültigen Jahre.
    public func weeks(firstWeekday: Int) -> [[CalendarDay?]] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let first = firstDay.date(timeZone: .gmt)
        let lead = (calendar.component(.weekday, from: first) - firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: first)!.count
        return stride(from: -lead, to: count, by: 7).map { start in
            (start..<start + 7).map { offset in
                if (0..<count).contains(offset) { return CalendarDay(year: year, month: month, day: offset + 1) }
                let day = CalendarDay(calendar.date(byAdding: .day, value: offset, to: first)!, timeZone: .gmt)
                let neighbor = adding(offset < 0 ? -1 : 1)
                return neighbor != self && neighbor.contains(day) ? day : nil
            }
        }
    }
}

/// Wert einer Eigenschaft. In der Datei ein Objekt mit genau einem Feld, etwa {"number": 3}.
public enum PropertyValue: Hashable, Codable, Sendable {
    case text(String)
    case number(Double)
    case select(UUID)
    case multiSelect([UUID])
    case date(CalendarDay)
    case checkbox(Bool)
    case url(String)
    case relation([UUID])

    public var kind: PropertyKind {
        switch self {
        case .text: .text
        case .number: .number
        case .select: .select
        case .multiSelect: .multiSelect
        case .date: .date
        case .checkbox: .checkbox
        case .url: .url
        case .relation: .relation
        }
    }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ kind: PropertyKind) { stringValue = kind.rawValue }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        guard container.allKeys.count == 1, let key = container.allKeys.first, let kind = PropertyKind(rawValue: key.stringValue)
        else { throw PageFormatError.invalidValue("values") }
        switch kind {
        case .text: self = .text(try container.decode(String.self, forKey: key))
        case .number: self = .number(try container.decode(Double.self, forKey: key))
        case .select: self = .select(try container.decode(UUID.self, forKey: key))
        case .multiSelect: self = .multiSelect(try container.decode([UUID].self, forKey: key))
        case .date:
            guard let day = CalendarDay(try container.decode(String.self, forKey: key)) else {
                throw PageFormatError.invalidValue("values.date")
            }
            self = .date(day)
        case .checkbox: self = .checkbox(try container.decode(Bool.self, forKey: key))
        case .url: self = .url(try container.decode(String.self, forKey: key))
        case .relation: self = .relation(try container.decode([UUID].self, forKey: key))
        case .reverse, .rollup: throw PageFormatError.invalidValue("values")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        let key = Key(kind)
        switch self {
        case .text(let value), .url(let value): try container.encode(value, forKey: key)
        case .number(let value): try container.encode(value, forKey: key)
        case .select(let value): try container.encode(value, forKey: key)
        case .multiSelect(let value), .relation(let value): try container.encode(value, forKey: key)
        case .date(let value): try container.encode(value.iso, forKey: key)
        case .checkbox(let value): try container.encode(value, forKey: key)
        }
    }

    /// Versteht Komma und Punkt, das hintere Zeichen gilt als Dezimaltrenner.
    public static func parseNumber(_ text: String) -> Double? {
        var text = text.filter { !$0.isWhitespace }
        if let comma = text.lastIndex(of: ","), let point = text.lastIndex(of: ".") {
            text.removeAll { $0 == (comma > point ? "." : ",") }
        }
        guard let number = Double(text.replacingOccurrences(of: ",", with: ".")), number.isFinite else { return nil }
        return number
    }
}

public struct SelectOption: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var color: BlockColor?

    public init(id: UUID = UUID(), name: String, color: BlockColor? = nil) {
        self.id = id
        self.name = name
        self.color = color
    }
}

public struct DatabaseProperty: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: PropertyKind
    /// Nur bei Auswahl und Mehrfachauswahl.
    public var options: [SelectOption]?
    /// Verknüpfung: Zieldatenbank. Gegenspalte: Datenbank mit der Verknüpfung.
    public var databaseID: UUID?
    /// Gegenspalte: Verknüpfung in der anderen Datenbank. Auswertung: Spalte dieser Datenbank, über die gerechnet wird.
    public var relationID: UUID?
    /// Auswertung: Zahlenspalte der verknüpften Datenbank.
    public var columnID: UUID?
    public var function: RollupFunction?

    public init(
        id: UUID = UUID(), name: String, kind: PropertyKind, options: [SelectOption]? = nil,
        databaseID: UUID? = nil, relationID: UUID? = nil, columnID: UUID? = nil, function: RollupFunction? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.options = options
        self.databaseID = databaseID
        self.relationID = relationID
        self.columnID = columnID
        self.function = function
    }

    public func option(_ id: UUID) -> SelectOption? { options?.first { $0.id == id } }

    /// Liefert die vorhandene Auswahl mit diesem Namen oder legt sie an.
    public mutating func optionID(named name: String) -> UUID {
        if let known = options?.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) { return known.id }
        let count = options?.count ?? 0
        let new = SelectOption(name: name, color: BlockColor.allCases[count % BlockColor.allCases.count])
        options = (options ?? []) + [new]
        return new.id
    }
}

public struct ViewSort: Hashable, Codable, Sendable {
    /// nil sortiert nach dem Titel.
    public var propertyID: UUID?
    public var ascending: Bool

    public init(propertyID: UUID?, ascending: Bool = true) {
        self.propertyID = propertyID
        self.ascending = ascending
    }
}

public enum FilterCondition: String, Codable, Sendable, CaseIterable {
    case contains, equals, notEquals, greater, less, isEmpty, isNotEmpty, isChecked, isNotChecked

    public var needsValue: Bool {
        switch self {
        case .contains, .equals, .notEquals, .greater, .less: true
        case .isEmpty, .isNotEmpty, .isChecked, .isNotChecked: false
        }
    }

    public static func available(for kind: PropertyKind) -> [FilterCondition] {
        switch kind {
        case .text, .url: [.contains, .equals, .notEquals, .isEmpty, .isNotEmpty]
        case .number, .date, .rollup: [.equals, .greater, .less, .isEmpty, .isNotEmpty]
        case .select, .multiSelect, .relation, .reverse: [.equals, .notEquals, .isEmpty, .isNotEmpty]
        case .checkbox: [.isChecked, .isNotChecked]
        }
    }
}

public struct ViewFilter: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    /// nil filtert nach dem Titel.
    public var propertyID: UUID?
    public var condition: FilterCondition
    /// Bei Auswahl und Mehrfachauswahl immer eine einzelne Auswahl, bei Verknüpfungen als `select` ein Eintrag.
    public var value: PropertyValue?

    public init(id: UUID = UUID(), propertyID: UUID?, condition: FilterCondition, value: PropertyValue? = nil) {
        self.id = id
        self.propertyID = propertyID
        self.condition = condition
        self.value = value
    }
}

public struct SavedView: Identifiable, Hashable, Codable, Sendable {
    public enum Layout: String, Codable, Sendable, CaseIterable { case table, board, calendar }

    public static let titleColumn = "title"

    public var id: UUID
    public var name: String
    public var layout: Layout
    public var hidden: [UUID]?
    /// Spaltenbreiten nach Eigenschafts-ID, für den Titel unter "title".
    public var widths: [String: Double]?
    public var groupBy: UUID?
    /// Datumsspalte des Kalenders.
    public var dateBy: UUID?
    public var sort: ViewSort?
    public var filters: [ViewFilter]?

    public init(id: UUID = UUID(), name: String, layout: Layout, groupBy: UUID? = nil) {
        self.id = id
        self.name = name
        self.layout = layout
        self.groupBy = groupBy
    }
}

public struct Database: Hashable, Codable, Sendable {
    public var properties: [DatabaseProperty]
    /// Mindestens eine.
    public var views: [SavedView]

    public init(properties: [DatabaseProperty], views: [SavedView]) {
        self.properties = properties
        self.views = views
    }

    public func property(_ id: UUID) -> DatabaseProperty? { properties.first { $0.id == id } }

    /// Wert, sofern er zum heutigen Typ passt. Andere Werte bleiben unverändert in der Datei.
    /// Gegenspalten erscheinen als Verknüpfung, Auswertungen als Zahl.
    public func value(of property: DatabaseProperty, in page: Page, index: PageIndex = .empty) -> PropertyValue? {
        switch property.kind {
        case .relation, .reverse:
            let ids = linkedIDs(property, page, index)
            return ids.isEmpty ? nil : .relation(ids)
        case .rollup: return rollup(property, page, index).map(PropertyValue.number)
        default: break
        }
        guard let value = page.values[property.id], value.kind == property.kind else { return nil }
        switch value {
        case .text(let text), .url(let text): return text.isEmpty ? nil : value
        case .select(let id): return property.option(id) == nil ? nil : value
        case .multiSelect(let ids):
            let known = ids.filter { property.option($0) != nil }
            return known.isEmpty ? nil : .multiSelect(known)
        case .number, .date, .checkbox, .relation: return value
        }
    }

    /// Lesbarer Text eines Werts. Haken erscheinen als ✓.
    public func text(
        of property: DatabaseProperty, in page: Page, index: PageIndex = .empty, locale: Locale = .current
    ) -> String {
        switch value(of: property, in: page, index: index) {
        case nil, .checkbox(false): ""
        case .checkbox(true): "✓"
        case .text(let text), .url(let text): text
        case .number(let number): Self.format(number, locale: locale)
        case .select(let id): property.option(id)?.name ?? ""
        case .multiSelect(let ids): ids.compactMap { property.option($0)?.name }.joined(separator: ", ")
        case .date(let day): day.iso
        case .relation(let ids): ids.map(index.title).joined(separator: ", ")
        }
    }

    public static func format(_ number: Double, locale: Locale = .current) -> String {
        number.formatted(.number.grouping(.never).precision(.fractionLength(0...10)).locale(locale))
    }

    // MARK: Einträge einer Ansicht

    public func rows(_ entries: [Page], in view: SavedView, index: PageIndex = .empty) -> [Page] {
        let filters = view.filters ?? []
        let visible = entries.filter { entry in filters.allSatisfy { matches(entry, $0, index: index) } }.sorted(by: PageTree.precedes)
        guard let sort = view.sort else { return visible }
        if let id = sort.propertyID {
            guard let property = property(id) else { return visible }
            let keyed = visible.enumerated().map { (offset: $0.offset, page: $0.element, key: sortKey(property, $0.element, index)) }
            // Leere Werte stehen in beiden Richtungen am Ende.
            return keyed.sorted { left, right in
                switch (left.key, right.key) {
                case (nil, nil): return left.offset < right.offset
                case (nil, _): return false
                case (_, nil): return true
                case (let a?, let b?):
                    let order = a.compare(b)
                    if order == .orderedSame { return left.offset < right.offset }
                    return order == (sort.ascending ? .orderedAscending : .orderedDescending)
                }
            }.map(\.page)
        }
        return visible.enumerated().sorted {
            let order = $0.element.title.localizedStandardCompare($1.element.title)
            if order == .orderedSame { return $0.offset < $1.offset }
            return order == (sort.ascending ? .orderedAscending : .orderedDescending)
        }.map(\.element)
    }

    private enum SortKey {
        case number(Double), text(String)

        func compare(_ other: SortKey) -> ComparisonResult {
            switch (self, other) {
            case (.number(let a), .number(let b)): a == b ? .orderedSame : (a < b ? .orderedAscending : .orderedDescending)
            case (.text(let a), .text(let b)): a.localizedStandardCompare(b)
            case (.number, .text): .orderedAscending
            case (.text, .number): .orderedDescending
            }
        }
    }

    /// Auswahlwerte sortieren in der Reihenfolge ihrer Liste.
    private func sortKey(_ property: DatabaseProperty, _ page: Page, _ index: PageIndex) -> SortKey? {
        if property.kind == .checkbox { return .number(value(of: property, in: page) == .checkbox(true) ? 1 : 0) }
        func rank(_ id: UUID) -> Double { Double(property.options?.firstIndex { $0.id == id } ?? 0) }
        return switch value(of: property, in: page, index: index) {
        case nil: nil
        case .text(let text), .url(let text): .text(text)
        case .number(let number): .number(number)
        case .select(let id): .number(rank(id))
        case .multiSelect(let ids): ids.map(rank).min().map(SortKey.number)
        case .date(let day): .number(Double(day.year * 10_000 + day.month * 100 + day.day))
        case .checkbox(let isOn): .number(isOn ? 1 : 0)
        case .relation(let ids): ids.first.map { .text(index.title($0)) }
        }
    }

    /// Unvollständige Bedingungen und solche ohne Spalte blenden nichts aus.
    public func matches(_ page: Page, _ filter: ViewFilter, index: PageIndex = .empty) -> Bool {
        let value: PropertyValue?
        if let id = filter.propertyID {
            guard let property = property(id), FilterCondition.available(for: property.kind).contains(filter.condition) else { return true }
            value = self.value(of: property, in: page, index: index)
        } else {
            value = page.title.isEmpty ? nil : .text(page.title)
        }
        switch filter.condition {
        case .isEmpty: return value == nil
        case .isNotEmpty: return value != nil
        case .isChecked: return value == .checkbox(true)
        case .isNotChecked: return value != .checkbox(true)
        case .contains, .equals, .notEquals, .greater, .less: break
        }
        switch filter.value {
        case nil: return true
        case .text(let needle), .url(let needle):
            if needle.isEmpty { return true }
            let text: String = switch value { case .text(let text), .url(let text): text; default: "" }
            let isSame = text.localizedCaseInsensitiveCompare(needle) == .orderedSame
            return switch filter.condition {
            case .contains: text.localizedCaseInsensitiveContains(needle)
            case .equals: isSame
            default: !isSame
            }
        case .number(let limit):
            guard case .number(let number) = value else { return false }
            return filter.condition == .equals ? number == limit : (filter.condition == .greater ? number > limit : number < limit)
        case .date(let limit):
            guard case .date(let day) = value else { return false }
            return filter.condition == .equals ? day == limit : (filter.condition == .greater ? day > limit : day < limit)
        case .select(let id):
            let isChosen = switch value {
            case .select(let chosen): chosen == id
            case .multiSelect(let ids), .relation(let ids): ids.contains(id)
            default: false
            }
            return filter.condition == .notEquals ? !isChosen : isChosen
        case .multiSelect, .checkbox, .relation: return true
        }
    }

    /// Werte, mit denen ein neuer Eintrag in der gefilterten Ansicht sichtbar bleibt.
    public func defaults(for view: SavedView) -> [UUID: PropertyValue] {
        var result: [UUID: PropertyValue] = [:]
        for filter in view.filters ?? [] {
            guard let id = filter.propertyID, let property = property(id) else { continue }
            switch (filter.condition, filter.value) {
            case (.isChecked, _): result[id] = .checkbox(true)
            case (.equals, .select(let option)?) where property.kind == .multiSelect: result[id] = .multiSelect([option])
            case (.equals, .select(let entry)?) where property.kind == .relation: result[id] = .relation([entry])
            case (.equals, let value?) where value.kind == property.kind: result[id] = value
            default: break
            }
        }
        return result
    }

    /// Spalten des Boards. Die erste sammelt Einträge ohne Wert.
    public func groups(_ rows: [Page], by property: DatabaseProperty) -> [(option: SelectOption?, entries: [Page])] {
        let grouped = Dictionary(grouping: rows) { page -> UUID? in
            if case .select(let id) = value(of: property, in: page) { return id }
            return nil
        }
        return [(nil, grouped[nil] ?? [])] + (property.options ?? []).map { ($0, grouped[$0.id] ?? []) }
    }

    public func groupProperty(of view: SavedView) -> DatabaseProperty? {
        view.groupBy.flatMap(property).flatMap { $0.kind == .select ? $0 : nil } ?? properties.first { $0.kind == .select }
    }

    /// Ohne eigene Wahl gilt die erste Datumsspalte.
    public func dateProperty(of view: SavedView) -> DatabaseProperty? {
        view.dateBy.flatMap(property).flatMap { $0.kind == .date ? $0 : nil } ?? properties.first { $0.kind == .date }
    }

    /// Einträge des Kalenders nach Tag. Die Reihenfolge der Ansicht bleibt erhalten.
    public func days(_ rows: [Page], by property: DatabaseProperty) -> (dated: [CalendarDay: [Page]], undated: [Page]) {
        var dated: [CalendarDay: [Page]] = [:], undated: [Page] = []
        for page in rows {
            if case .date(let day) = value(of: property, in: page) { dated[day, default: []].append(page) } else { undated.append(page) }
        }
        return (dated, undated)
    }

    // MARK: Aufbau ändern

    /// Entfernt nur die Spalte. Die Werte bleiben in den Einträgen.
    public mutating func removeProperty(_ id: UUID) {
        properties.removeAll { $0.id == id }
        for index in views.indices {
            views[index].hidden?.removeAll { $0 == id }
            views[index].widths?[id.uuidString] = nil
            views[index].filters?.removeAll { $0.propertyID == id }
            if views[index].sort?.propertyID == id { views[index].sort = nil }
            if views[index].groupBy == id { views[index].groupBy = nil }
            if views[index].dateBy == id { views[index].dateBy = nil }
        }
    }

    public mutating func moveProperty(_ id: UUID, by step: Int) {
        guard let index = properties.firstIndex(where: { $0.id == id }), properties.indices.contains(index + step) else { return }
        properties.swapAt(index, index + step)
    }

    public struct Conversion: Sendable {
        public let database: Database
        public let values: [UUID: PropertyValue]
        /// Einträge, deren Wert sich nicht umwandeln lässt. Er bleibt in der Datei, wird aber nicht mehr angezeigt.
        public let unconvertible: Int
    }

    public func converting(_ id: UUID, to kind: PropertyKind, entries: [Page]) -> Conversion {
        guard let index = properties.firstIndex(where: { $0.id == id }), properties[index].kind != kind,
              properties[index].kind.isBasic, kind.isBasic else {
            return Conversion(database: self, values: [:], unconvertible: 0)
        }
        let old = properties[index]
        var new = old
        new.kind = kind
        let keepsOptions = kind == .select || kind == .multiSelect
        new.options = keepsOptions ? (old.options ?? []) : nil
        var values: [UUID: PropertyValue] = [:]
        var unconvertible = 0
        for entry in entries.sorted(by: PageTree.precedes) {
            guard let value = value(of: old, in: entry) else { continue }
            let text = text(of: old, in: entry, locale: Locale(identifier: "en_US_POSIX"))
            let converted: PropertyValue? = switch (kind, value) {
            case (.text, _): text.isEmpty ? nil : .text(text)
            case (.url, .text(let address)): .url(address)
            case (.number, .text(let text)): PropertyValue.parseNumber(text).map(PropertyValue.number)
            case (.number, .checkbox(let isOn)): .number(isOn ? 1 : 0)
            case (.date, .text(let text)): CalendarDay(text).map(PropertyValue.date)
            case (.select, .multiSelect(let ids)): ids.count == 1 ? .select(ids[0]) : nil
            case (.multiSelect, .select(let id)): .multiSelect([id])
            case (.select, .text(let text)): .select(new.optionID(named: text))
            case (.multiSelect, .text(let text)):
                .multiSelect(text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }.reduce(into: []) { ids, name in
                        let id = new.optionID(named: name)
                        if !ids.contains(id) { ids.append(id) }
                    })
            case (.checkbox, .number(let number)) where number == 0 || number == 1: .checkbox(number == 1)
            default: nil
            }
            if let converted { values[entry.id] = converted } else if value != .checkbox(false) { unconvertible += 1 }
        }
        var database = self
        database.properties[index] = new
        for position in database.views.indices {
            // Bedingungen des alten Typs ergeben für den neuen keinen Sinn.
            database.views[position].filters?.removeAll { $0.propertyID == id }
            if kind != .select, database.views[position].groupBy == id { database.views[position].groupBy = nil }
            if kind != .date, database.views[position].dateBy == id { database.views[position].dateBy = nil }
        }
        return Conversion(database: database, values: values, unconvertible: unconvertible)
    }

    // MARK: Format

    /// Prüft, was die Feldtypen allein nicht ausdrücken.
    func validate() throws {
        func unique(_ ids: [UUID], _ path: String) throws {
            guard Set(ids).count == ids.count else { throw PageFormatError.invalidValue(path) }
        }
        guard !views.isEmpty else { throw PageFormatError.invalidValue("database.views") }
        try unique(properties.map(\.id), "database.properties")
        try unique(views.map(\.id), "database.views")
        for property in properties {
            try unique((property.options ?? []).map(\.id), "database.options")
            let isComplete = switch property.kind {
            case .relation: property.databaseID != nil
            case .reverse: property.databaseID != nil && property.relationID != nil
            case .rollup: property.relationID != nil && property.function != nil
            default: true
            }
            guard isComplete else { throw PageFormatError.invalidValue("database.properties") }
        }
        for view in views { try unique((view.filters ?? []).map(\.id), "database.filters") }
    }

    static func rejectUnknown(in object: [String: Any], using check: ([String: Any], Set<String>) throws -> Void) throws {
        func items(_ value: Any?) -> [[String: Any]] { value as? [[String: Any]] ?? [] }
        try check(object, ["properties", "views"])
        for property in items(object["properties"]) {
            try check(property, ["id", "name", "kind", "options", "databaseID", "relationID", "columnID", "function"])
            for option in items(property["options"]) { try check(option, ["id", "name", "color"]) }
        }
        for view in items(object["views"]) {
            try check(view, ["id", "name", "layout", "hidden", "widths", "groupBy", "dateBy", "sort", "filters"])
            if let sort = view["sort"] as? [String: Any] { try check(sort, ["propertyID", "ascending"]) }
            for filter in items(view["filters"]) { try check(filter, ["id", "propertyID", "condition", "value"]) }
        }
    }
}
