import Foundation

public enum CSVExporter {
    /// A view with its filters, its sorting and its visible properties. Regions with a decimal comma separate
    /// columns with a semicolon, as spreadsheets there expect.
    public static func table(
        database: Database, view: SavedView, entries: [Page], index: PageIndex = .empty, titleColumn: String = "Name", locale: Locale = .current
    ) -> String {
        let separator = locale.decimalSeparator == "," ? ";" : ","
        func cell(_ text: String) -> String {
            let needsQuotes = text.unicodeScalars.contains { "\"\r\n\t".unicodeScalars.contains($0) } || text.contains(separator)
                || text.first?.isWhitespace == true || text.last?.isWhitespace == true
            return needsQuotes ? "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : text
        }
        let columns = database.properties.filter { !(view.hidden ?? []).contains($0.id) }
        let rows = database.rows(entries, in: view, index: index).map { entry in
            [entry.title] + columns.map { property in
                // The words that Notion writes and the import recognizes.
                if property.kind == .checkbox { return database.value(of: property, in: entry) == .checkbox(true) ? "Yes" : "No" }
                return database.text(of: property, in: entry, index: index, locale: locale)
            }
        }
        return ([[titleColumn] + columns.map(\.name)] + rows).map { $0.map(cell).joined(separator: separator) + "\r\n" }.joined()
    }
}
