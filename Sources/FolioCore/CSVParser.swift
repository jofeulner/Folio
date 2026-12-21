import Foundation

/// Kommagetrennte Werte nach RFC 4180, auch mit Zeilenumbrüchen in Anführungszeichen.
enum CSVParser {
    static func rows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        var isQuoted = false
        // Unicode-Skalare, weil Swift "\r\n" sonst als ein Zeichen liest.
        let input = Array((text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text).unicodeScalars)
        var index = 0
        func endRow() {
            row.append(field)
            field = ""
            if row != [""] { rows.append(row) }
            row = []
        }
        while index < input.count {
            let scalar = input[index]
            if isQuoted {
                if scalar == "\"" {
                    if index + 1 < input.count, input[index + 1] == "\"" {
                        field.unicodeScalars.append("\"")
                        index += 1
                    } else {
                        isQuoted = false
                    }
                } else {
                    field.unicodeScalars.append(scalar)
                }
            } else {
                switch scalar {
                case "\"" where field.isEmpty: isQuoted = true
                case ",":
                    row.append(field)
                    field = ""
                case "\r": break
                case "\n": endRow()
                default: field.unicodeScalars.append(scalar)
                }
            }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }
}

/// Leitet Spaltentypen ab. Nur wenn jeder Wert verlustfrei passt, sonst bleibt es Text.
enum ColumnInference {
    static func column(named name: String, values: [String]) -> (property: DatabaseProperty, values: [PropertyValue?]) {
        let trimmed = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let filled = trimmed.filter { !$0.isEmpty }
        func plain(_ kind: PropertyKind, _ convert: (String) -> PropertyValue?) -> (DatabaseProperty, [PropertyValue?])? {
            let converted = trimmed.map { $0.isEmpty ? nil : convert($0) }
            guard zip(trimmed, converted).allSatisfy({ $0.0.isEmpty || $0.1 != nil }) else { return nil }
            return (DatabaseProperty(name: name, kind: kind), converted)
        }
        func text() -> (DatabaseProperty, [PropertyValue?]) {
            (DatabaseProperty(name: name, kind: .text), values.map { $0.isEmpty ? nil : .text($0) })
        }
        guard !filled.isEmpty else { return text() }
        if filled.count == values.count, let result = plain(.checkbox, { ["Yes": true, "No": false][$0].map(PropertyValue.checkbox) }) { return result }
        if let result = plain(.number, { number($0).map(PropertyValue.number) }) { return result }
        if let result = plain(.date, { date($0).map(PropertyValue.date) }) { return result }
        if let result = plain(.url, { InlineMarkdown.isWebAddress($0) && !$0.hasPrefix("mailto") ? .url($0) : nil }) { return result }

        // Auswahl nur bei kurzen Werten, die sich im Schnitt mindestens einmal wiederholen.
        func isChoice(_ items: [String], limit: Int) -> Bool {
            let distinct = Set(items)
            return distinct.count <= limit && distinct.count * 2 <= items.count
                && distinct.allSatisfy { !$0.isEmpty && $0.count <= 40 && !$0.contains("\n") }
        }
        if filled.allSatisfy({ !$0.contains(",") }), isChoice(filled, limit: 20) {
            var property = DatabaseProperty(name: name, kind: .select, options: [])
            let ids = trimmed.map { $0.isEmpty ? nil : PropertyValue.select(exactOption($0, in: &property)) }
            return (property, ids)
        }
        let lists = trimmed.map { $0.isEmpty ? [] : $0.components(separatedBy: ", ") }
        if lists.contains(where: { $0.count > 1 }), isChoice(lists.flatMap { $0 }, limit: 30), lists.allSatisfy({ Set($0).count == $0.count }) {
            var property = DatabaseProperty(name: name, kind: .multiSelect, options: [])
            let ids = lists.map { $0.isEmpty ? nil : PropertyValue.multiSelect($0.map { exactOption($0, in: &property) }) }
            return (property, ids)
        }
        return text()
    }

    /// Anders als beim Tippen bleiben Schreibweisen getrennt, damit nichts zusammenfällt.
    private static func exactOption(_ name: String, in property: inout DatabaseProperty) -> UUID {
        if let known = property.options?.first(where: { $0.name == name }) { return known.id }
        let count = property.options?.count ?? 0
        let new = SelectOption(name: name, color: BlockColor.allCases[count % BlockColor.allCases.count])
        property.options = (property.options ?? []) + [new]
        return new.id
    }

    /// Keine führenden Nullen und höchstens 15 Stellen, sonst gingen Telefonnummern oder Kennungen kaputt.
    static func number(_ text: String) -> Double? {
        guard text.wholeMatch(of: /-?(0|[1-9][0-9]*|[1-9][0-9]{0,2}(,[0-9]{3})+)(\.[0-9]+)?/) != nil,
              text.filter(\.isNumber).count <= 15 else { return nil }
        return Double(text.replacingOccurrences(of: ",", with: ""))
    }

    /// Nur reine Tage. Uhrzeiten und Zeiträume kann Folio nicht speichern, sie bleiben Text.
    static func date(_ text: String) -> CalendarDay? {
        if let match = text.wholeMatch(of: /([A-Za-z]+) ([0-9]{1,2}), ([0-9]{4})/) {
            let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
            let name = match.1.lowercased()
            guard name.count >= 3, let month = months.firstIndex(where: { $0 == name || $0.prefix(3) == name }),
                  let day = Int(match.2), let year = Int(match.3) else { return nil }
            return CalendarDay(year: year, month: month + 1, day: day)
        }
        guard text.wholeMatch(of: /[0-9]{4}[-\/][0-9]{2}[-\/][0-9]{2}|[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4}/) != nil else { return nil }
        return CalendarDay(text.replacingOccurrences(of: "/", with: "-"))
    }
}
