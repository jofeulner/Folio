import Foundation

/// Comma-separated values according to RFC 4180, including line breaks inside quotes.
enum CSVParser {
    /// Splits a file whose separator is unknown. Spreadsheets also write semicolons and tabs.
    static func detect(_ text: String) -> (rows: [[String]], separator: Unicode.Scalar?) {
        // Hint that Excel understands and that is not part of the table.
        if let hint = text.prefixMatch(of: /"?sep=(.)"?\r?(\n|$)/), let scalar = hint.1.unicodeScalars.first {
            return (rows(String(text[hint.range.upperBound...]), separator: scalar), scalar)
        }
        let separator = separator(of: text)
        return (rows(text, separator: separator), separator)
    }

    /// nil if the header contains none: then there is a single column, whatever the texts below contain.
    private static func separator(of text: String) -> Unicode.Scalar? {
        // The beginning is enough. Its last row may be cut off.
        let isLong = text.unicodeScalars.count > 50_000
        let start = isLong ? String(String.UnicodeScalarView(text.unicodeScalars.prefix(50_000))) : text
        var best: (separator: Unicode.Scalar, score: (Int, Double, Int))?
        for candidate in [",", ";", "\t"] as [Unicode.Scalar] {
            var sample = rows(start, separator: candidate)
            if isLong, sample.count > 1 { sample.removeLast() }
            guard let header = sample.first, header.count > 1 else { continue }
            // A comma followed by a space usually belongs to a text.
            let tight = header.dropFirst().count { $0.first != " " }
            let consistent = Double(sample.count { $0.count == header.count }) / Double(sample.count)
            let score = (min(tight, 1), consistent, tight)
            if best.map({ $0.score < score }) ?? true { best = (candidate, score) }
        }
        return best?.separator
    }

    static func rows(_ text: String, separator: Unicode.Scalar? = ",") -> [[String]] {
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
                case _ where scalar == separator:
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

/// How a file writes decimals.
enum DecimalStyle { case dot, comma, unknown }

/// Infers property types. Only if every value fits without loss, otherwise it stays text.
enum ColumnInference {
    static func column(named name: String, values: [String], decimals: DecimalStyle = .dot) -> (property: DatabaseProperty, values: [PropertyValue?]) {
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
        let dots = plain(.number, { number($0).map(PropertyValue.number) })
        let commas = decimals == .dot ? nil : plain(.number, { commaNumber($0).map(PropertyValue.number) })
        switch (commas, dots) {
        case (let commas?, let dots?) where decimals == .unknown && commas.1 != dots.1: return text()
        case (let commas?, _): return isAmbiguous(filled) || hasUnevenZeros(filled.map(swapped)) ? text() : commas
        case (nil, let dots?): return hasUnevenZeros(filled) ? text() : dots
        case (nil, nil): break
        }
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

    /// No leading zeros and at most 15 significant digits, otherwise phone numbers or identifiers would break.
    static func number(_ text: String) -> Double? {
        guard text.wholeMatch(of: /-?(0|[1-9][0-9]*|[1-9][0-9]{0,2}(,[0-9]{3})+)(\.[0-9]+)?/) != nil,
              text.filter(\.isNumber).drop(while: { $0 == "0" }).count <= 15 else { return nil }
        return Double(text.replacingOccurrences(of: ",", with: ""))
    }

    /// The same with a decimal comma and dots between thousands.
    static func commaNumber(_ text: String) -> Double? { number(swapped(text)) }

    private static func swapped(_ text: String) -> String { String(text.map { $0 == "," ? "." : ($0 == "." ? "," : $0) }) }

    /// "1.1" next to "1.10" are versions or chapters, not amounts. As numbers they would become equal.
    private static func hasUnevenZeros(_ values: [String]) -> Bool {
        let decimals = values.compactMap { value in value.firstIndex(of: ".").map { value[value.index(after: $0)...] } }
        return Set(decimals.map(\.count)).count > 1 && decimals.contains { $0.last == "0" }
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
