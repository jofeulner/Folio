import FolioCore
import Foundation

/// Looks up texts in the resource bundle. The keys are the German texts.
func L(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .resources)
}

extension BlockKind {
    var label: String {
        switch self {
        case .paragraph: L("Text")
        case .heading1: L("Überschrift 1")
        case .heading2: L("Überschrift 2")
        case .heading3: L("Überschrift 3")
        case .task: L("Aufgabe")
        case .bulleted: L("Aufzählung")
        case .numbered: L("Nummerierte Liste")
        case .toggle: L("Aufklappliste")
        case .quote: L("Zitat")
        case .callout: L("Hinweis")
        case .code: L("Code")
        case .table: L("Tabelle")
        case .divider: L("Trennlinie")
        case .image: L("Bild")
        case .file: L("Datei")
        case .page: L("Seite")
        }
    }

    var hint: String {
        switch self {
        case .paragraph: L("Einfach losschreiben")
        case .heading1: L("Große Abschnittsüberschrift")
        case .heading2: L("Mittlere Abschnittsüberschrift")
        case .heading3: L("Kleine Abschnittsüberschrift")
        case .task: L("Zum Abhaken")
        case .bulleted: L("Einfache Liste mit Punkten")
        case .numbered: L("Liste mit Nummern")
        case .toggle: L("Inhalte ein- und ausklappen")
        case .quote: L("Ein Zitat hervorheben")
        case .callout: L("Text mit Symbol und Hintergrund")
        case .code: L("Text in fester Zeichenbreite")
        case .table: L("Einfache Tabelle im Text")
        case .divider: L("Abschnitte optisch trennen")
        case .image: L("Bild aus einer Datei")
        case .file: L("PDF, Dokument oder andere Datei anhängen")
        case .page: L("Unterseite anlegen und verlinken")
        }
    }

    /// Additional search terms for the slash menu, independent of the language.
    var keywords: [String] {
        switch self {
        case .paragraph: ["absatz", "paragraph"]
        case .heading1: ["h1"]
        case .heading2: ["h2"]
        case .heading3: ["h3"]
        case .task: ["todo", "checkbox"]
        case .bulleted: ["bullet", "liste"]
        case .numbered: ["1."]
        case .toggle: ["toggle"]
        case .quote: ["quote"]
        case .callout: ["callout"]
        case .code: []
        case .table: ["table", "tabelle"]
        case .divider: ["divider", "linie"]
        case .image: ["image", "foto"]
        case .file: ["file", "anhang", "pdf"]
        case .page: ["page", "unterseite"]
        }
    }

    var symbol: String {
        switch self {
        case .paragraph: "text.alignleft"
        case .heading1: "1.square"
        case .heading2: "2.square"
        case .heading3: "3.square"
        case .task: "checkmark.square"
        case .bulleted: "list.bullet"
        case .numbered: "list.number"
        case .toggle: "chevron.right"
        case .quote: "text.quote"
        case .callout: "lightbulb"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .table: "square.grid.3x3"
        case .divider: "minus"
        case .image: "photo"
        case .file: "paperclip"
        case .page: "doc.text"
        }
    }
}

extension SlashOption {
    var label: String { if case .block(let kind) = self { kind.label } else { L("Datenbank") } }
    var hint: String { if case .block(let kind) = self { kind.hint } else { L("Einträge als Tabelle und Board") } }
    var symbol: String { if case .block(let kind) = self { kind.symbol } else { "tablecells" } }
    var keywords: [String] { if case .block(let kind) = self { kind.keywords } else { ["database", "tabelle", "board", "kanban"] } }
}

extension PropertyKind {
    var holdsSeveral: Bool { self == .multiSelect || self == .relation || self == .reverse }

    var label: String {
        switch self {
        case .text: L("Text")
        case .number: L("Zahl")
        case .select: L("Auswahl")
        case .multiSelect: L("Mehrfachauswahl")
        case .date: L("Datum")
        case .checkbox: L("Kontrollkästchen")
        case .url: L("Link")
        case .relation: L("Verknüpfung")
        case .reverse: L("Gegenspalte")
        case .rollup: L("Auswertung")
        }
    }

    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .number: "number"
        case .select: "chevron.down.circle"
        case .multiSelect: "list.bullet"
        case .date: "calendar"
        case .checkbox: "checkmark.square"
        case .url: "link"
        case .relation: "arrow.up.right"
        case .reverse: "arrow.down.left"
        case .rollup: "sum"
        }
    }
}

extension RollupFunction {
    var label: String {
        switch self {
        case .count: L("Anzahl")
        case .sum: L("Summe")
        case .average: L("Durchschnitt")
        case .min: L("Kleinster Wert")
        case .max: L("Größter Wert")
        }
    }
}

extension ColumnTotal {
    var label: String {
        switch self {
        case .filled: L("Ausgefüllt")
        case .empty: L("Leer")
        case .checked: L("Angehakt")
        case .sum: L("Summe")
        case .average: L("Durchschnitt")
        case .min: L("Kleinster Wert")
        case .max: L("Größter Wert")
        }
    }
}

extension SavedView.Layout {
    var label: String {
        switch self {
        case .table: L("Tabelle")
        case .list: L("Liste")
        case .gallery: L("Galerie")
        case .board: L("Board")
        case .calendar: L("Kalender")
        }
    }
    var symbol: String {
        switch self {
        case .table: "tablecells"
        case .list: "list.bullet"
        case .gallery: "square.grid.2x2"
        case .board: "rectangle.split.3x1"
        case .calendar: "calendar"
        }
    }
}

extension FilterCondition {
    func label(for kind: PropertyKind) -> String {
        switch self {
        case .contains: L("enthält")
        case .equals: kind.holdsSeveral ? L("enthält") : L("ist")
        case .notEquals: kind.holdsSeveral ? L("enthält nicht") : L("ist nicht")
        case .greater: kind == .date ? L("nach") : L("größer als")
        case .less: kind == .date ? L("vor") : L("kleiner als")
        case .isEmpty: L("ist leer")
        case .isNotEmpty: L("ist nicht leer")
        case .isChecked: L("ist angehakt")
        case .isNotChecked: L("ist nicht angehakt")
        }
    }
}

extension BlockColor {
    var label: String {
        switch self {
        case .gray: L("Grau")
        case .brown: L("Braun")
        case .orange: L("Orange")
        case .yellow: L("Gelb")
        case .green: L("Grün")
        case .blue: L("Blau")
        case .purple: L("Violett")
        case .pink: L("Rosa")
        case .red: L("Rot")
        }
    }
}

enum LinkAddress {
    private static let schemes: Set = ["http", "https", "mailto"]

    /// Web and mail links only. Page files must not be able to launch other apps.
    static func url(_ address: String) -> URL? {
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), schemes.contains(scheme) else { return nil }
        return scheme == "mailto" || url.host()?.isEmpty == false ? url : nil
    }

    /// Adds https:// to input such as "example.org".
    static func normalized(_ address: String) -> String? {
        guard !address.contains(where: \.isWhitespace) else { return nil }
        if url(address) != nil { return address }
        guard !address.contains("://"), address.contains("."), !address.contains("@") else { return nil }
        return url("https://" + address) == nil ? nil : "https://" + address
    }
}

func displayTitle(_ title: String) -> String { title.isEmpty ? L("Ohne Titel") : title }

func describe(_ error: any Error) -> String {
    switch error {
    case WorkspaceError.notAWorkspace:
        L("Dieser Ordner enthält bereits andere Dateien und ist kein Folio-Workspace. Wähle einen leeren Ordner oder einen vorhandenen Workspace. Folio hat nichts verändert.")
    case WorkspaceError.workspaceNotDownloaded:
        L("Der Workspace ist noch nicht vollständig aus iCloud geladen. Der Download wurde angefordert. Versuche es danach erneut.")
    case WorkspaceError.pagesFolderMissing:
        L("Der Ordner „Pages“ fehlt oder ist noch nicht verfügbar. Folio legt ihn nicht neu an, damit keine Seiten verdeckt werden.")
    case WorkspaceError.manifestUnreadable(let reason):
        L("Die Datei workspace.json ist nicht lesbar. \(describe(reason))")
    case WorkspaceError.pageNotDownloaded:
        L("Die Seite ist noch nicht aus iCloud geladen. Dein Entwurf bleibt erhalten.")
    case WorkspaceError.changedExternally:
        L("Die Seite wurde außerhalb geändert oder ließ sich nicht sichern. Folio hat sie nicht gelöscht.")
    case WorkspaceError.invalidAssetName:
        L("Der Dateiname des Bildes ist ungültig.")
    case WorkspaceError.assetMissing:
        L("Die Datei fehlt im Ordner Assets.")
    case WorkspaceError.notAFile:
        L("Ordner und Pakete lassen sich nicht anhängen. Packe sie vorher als ZIP-Datei.")
    case WorkspaceError.notARegularFile:
        L("Das ist keine gewöhnliche Datei, sondern zum Beispiel ein Verweis auf einen anderen Ort. Folio öffnet sie nicht.")
    case WorkspaceError.linkedFolder:
        L("Der Ordner „Pages“ oder „Assets“ ist ein Verweis auf einen anderen Ort. Folio verwendet ihn nicht, weil er zu privaten Dateien führen könnte.")
    case WorkspaceError.assetUseUnknown:
        L("Mindestens eine Seite ist nicht lesbar, noch nicht geladen oder hat ungelöste iCloud-Versionen. Folio hat keine Dateien entfernt.")
    case WorkspaceError.fileExists:
        L("Am Zielort liegt bereits eine Datei. Folio überschreibt sie nicht.")
    case let error as PageFormatError:
        describe(error)
    case ImportError.unreadableArchive:
        L("Das Archiv ist beschädigt oder keine lesbare ZIP-Datei.")
    case ImportError.unsafeArchive:
        L("Das Archiv enthält Pfade, die aus seinem Ordner hinausführen. Folio hat es nicht entpackt.")
    case ImportError.archiveTooLarge:
        L("Das Archiv ist entpackt zu groß. Importiere es in mehreren Teilen.")
    case ImportError.diskFull:
        L("Der Speicherplatz auf diesem Mac reicht zum Entpacken nicht aus.")
    default:
        error.localizedDescription
    }
}

func describe(_ error: PageFormatError) -> String {
    switch error {
    case .invalidJSON: L("Kein gültiges JSON.")
    case .unsupportedSchemaVersion(let version?): L("Unbekannte Formatversion \(String(version)).")
    case .unsupportedSchemaVersion(nil): L("Die Formatversion fehlt.")
    case .unknownFields(let names): L("Unbekannte Felder: \(names.joined(separator: ", ")).")
    case .unknownBlockKind(let kind): L("Unbekannter Blocktyp „\(kind)“.")
    case .duplicateBlockID: L("Eine Block-ID kommt mehrfach vor.")
    case .missingTaskState: L("Bei einer Aufgabe fehlt der Status.")
    case .identifierMismatch: L("Dateiname und Seiten-ID stimmen nicht überein.")
    case .invalidValue(let path): L("Ungültiger oder fehlender Wert: \(path).")
    }
}

func describe(_ reason: ImportWarning.Reason) -> String {
    switch reason {
    case .unreferenced: L("Auf keiner Seite verwendet, nicht übernommen.")
    case .unreadable: L("Datei nicht lesbar, nicht übernommen.")
    case .tooLarge: L("Datei zu groß, nicht übernommen.")
    case .symbolicLink: L("Symbolischer Link, nicht übernommen.")
    case .missingTarget(let target): L("Ziel „\(target)“ nicht gefunden, der Text bleibt erhalten.")
    }
}

func describe(_ reason: PageProblem.Reason) -> String {
    switch reason {
    case .format(let error): describe(error)
    case .notDownloaded: L("Noch nicht aus iCloud geladen.")
    case .unexpectedFile: L("Diese Datei gehört nicht zum Workspace-Format.")
    case .unreadable(let message): message
    }
}
