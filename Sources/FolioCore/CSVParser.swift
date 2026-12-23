import Foundation

/// Comma-separated values according to RFC 4180, including line breaks inside quotes.
enum CSVParser {
    /// The most frequent candidate in the first row outside quotes. Spreadsheets also write semicolons and tabs.
    static func separator(of text: String) -> Unicode.Scalar {
        var counts: [Unicode.Scalar: Int] = [:], isQuoted = false
        for scalar in text.unicodeScalars {
            if scalar == "\"" { isQuoted.toggle() } else if !isQuoted {
                if scalar == "\n" { break }
                counts[scalar, default: 0] += 1
            }
        }
        let candidates: [Unicode.Scalar] = [",", ";", "\t"]
        return candidates.reduce(",") { counts[$1, default: 0] > counts[$0, default: 0] ? $1 : $0 }
    }

    static func rows(_ text: String, separator: Unicode.Scalar = ",") -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        var isQuoted = false
        // Unicode scalars, because Swift otherwise reads "\r\n" as one character.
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
                case separator:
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

/// Infers property types. Only if every value fits without loss, otherwise it stays text.
enum ColumnInference {
    static func column(named name: String, values: [String], decimalComma: Bool = false) -> (property: DatabaseProperty, values: [PropertyValue?]) {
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
        if decimalComma, let result = plain(.number, { commaNumber($0).map(PropertyValue.number) }) {
            return isAmbiguous(filled) ? text() : result
        }
        if let result = plain(.number, { number($0).map(PropertyValue.number) }) { return result }
        if let result = plain(.date, { date($0).map(PropertyValue.date) }) { return result }
        if let result = plain(.url, { InlineMarkdown.isWebAddress($0) && !$0.hasPrefix("mailto") ? .url($0) : nil }) { return result }

        // Select only for short values that repeat at least once on average.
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

    /// Unlike when typing, different spellings stay separate so that nothing is merged.
    private static func exactOption(_ name: String, in property: inout DatabaseProperty) -> UUID {
        if let known = property.options?.first(where: { $0.name == name }) { return known.id }
        let count = property.options?.count ?? 0
        let new = SelectOption(name: name, color: BlockColor.allCases[count % BlockColor.allCases.count])
        property.options = (property.options ?? []) + [new]
        return new.id
    }

    /// No leading zeros and at most 15 digits, otherwise phone numbers or identifiers would break.
    static func number(_ text: String) -> Double? {
        guard text.wholeMatch(of: /-?(0|[1-9][0-9]*|[1-9][0-9]{0,2}(,[0-9]{3})+)(\.[0-9]+)?/) != nil,
              text.filter(\.isNumber).count <= 15 else { return nil }
        return Double(text.replacingOccurrences(of: ",", with: ""))
    }

    /// The same with a decimal comma and dots between thousands.
    static func commaNumber(_ text: String) -> Double? {
        number(String(text.map { $0 == "," ? "." : ($0 == "." ? "," : $0) }))
    }

    /// "1.250" can be 1250 or 1.25. A decimal comma or a second dot elsewhere in the column settles it.
    private static func isAmbiguous(_ values: [String]) -> Bool {
        values.contains { $0.contains(".") } && !values.contains { $0.contains(",") || $0.count { $0 == "." } > 1 }
    }

    /// Plain days only. Folio cannot store times and periods; they stay text.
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
