import Foundation

public enum BlockKind: String, Codable, Sendable, CaseIterable {
    case paragraph, heading1, heading2, heading3, task, bulleted, numbered, toggle
    case quote, callout, code, table, divider, image, file, page

    /// Return führt diese Blöcke fort.
    public var isList: Bool { self == .task || self == .bulleted || self == .numbered || self == .toggle }
    public var hasText: Bool { self != .divider && self != .page && self != .table && self != .file }
}

/// Unterblöcke sind die folgenden Blöcke mit größerer Einrückung.
public struct Block: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var kind: BlockKind
    public var content: RichText
    public var indent: Int
    /// Nur bei Aufgaben gesetzt.
    public var checked: Bool?
    /// Nur bei Toggles wirksam.
    public var isCollapsed: Bool
    public var color: BlockColor?
    public var background: BlockColor?
    /// Emoji eines Callouts.
    public var icon: String?
    /// Dateiname unter Assets/, bei Bildern und Dateien. Der ursprüngliche Name einer Datei steht im Text.
    public var asset: String?
    /// Größe einer angehängten Datei in Byte.
    public var fileSize: Int?
    /// Verlinkte Unterseite.
    public var pageID: UUID?
    /// Sprache eines Codeblocks. Unbekannte Namen bleiben erhalten und werden nicht hervorgehoben.
    public var language: String?
    /// Nur bei Tabellen gesetzt.
    public var table: TextTable?

    public var text: String {
        get { content.text }
        set { content = RichText(newValue) }
    }

    public init(
        id: UUID = UUID(), kind: BlockKind = .paragraph, text: String = "", marks: [TextMark] = [],
        indent: Int = 0, checked: Bool? = nil
    ) {
        self.id = id
        self.kind = kind
        content = RichText(text, marks: marks)
        self.indent = indent
        self.checked = checked ?? (kind == .task ? false : nil)
        isCollapsed = false
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id, kind, text, marks, indent, checked, collapsed, color, background, icon, asset, pageID, language, table, fileSize
    }

    static let fieldNames = Set(CodingKeys.allCases.map(\.rawValue))

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(BlockKind.self, forKey: .kind)
        let text = try container.decode(String.self, forKey: .text)
        let marks = try container.decodeIfPresent([TextMark].self, forKey: .marks) ?? []
        content = try RichText.validated(text, marks: marks)
        indent = try container.decodeIfPresent(Int.self, forKey: .indent) ?? 0
        checked = try container.decodeIfPresent(Bool.self, forKey: .checked)
        isCollapsed = try container.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
        color = try container.decodeIfPresent(BlockColor.self, forKey: .color)
        background = try container.decodeIfPresent(BlockColor.self, forKey: .background)
        icon = try container.decodeIfPresent(String.self, forKey: .icon)
        asset = try container.decodeIfPresent(String.self, forKey: .asset)
        pageID = try container.decodeIfPresent(UUID.self, forKey: .pageID)
        language = try container.decodeIfPresent(String.self, forKey: .language)
        table = try container.decodeIfPresent(TextTable.self, forKey: .table)
        fileSize = try container.decodeIfPresent(Int.self, forKey: .fileSize)
        guard fileSize ?? 0 >= 0, kind == .file || fileSize == nil else { throw PageFormatError.invalidValue("fileSize") }
        guard (kind == .table) == (table != nil) else { throw PageFormatError.invalidValue("table") }
        guard indent >= 0 else { throw PageFormatError.invalidValue("indent") }
        guard asset.map(AssetName.isValid) ?? true else { throw PageFormatError.invalidValue("asset") }
    }

    /// Schreibt nur Felder, die vom Standard abweichen.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(content.text, forKey: .text)
        if !content.marks.isEmpty { try container.encode(content.marks, forKey: .marks) }
        if indent > 0 { try container.encode(indent, forKey: .indent) }
        try container.encodeIfPresent(checked, forKey: .checked)
        if isCollapsed { try container.encode(true, forKey: .collapsed) }
        try container.encodeIfPresent(color, forKey: .color)
        try container.encodeIfPresent(background, forKey: .background)
        try container.encodeIfPresent(icon, forKey: .icon)
        try container.encodeIfPresent(asset, forKey: .asset)
        try container.encodeIfPresent(pageID, forKey: .pageID)
        try container.encodeIfPresent(language, forKey: .language)
        try container.encodeIfPresent(table, forKey: .table)
        try container.encodeIfPresent(fileSize, forKey: .fileSize)
    }
}

/// Dateinamen aus Seitendateien dürfen nicht aus dem Ordner Assets herausführen.
public enum AssetName {
    public static func isValid(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0")
    }
}

public struct PageCover: Hashable, Codable, Sendable {
    /// Name eines eingebauten Verlaufs.
    public var preset: String?
    public var asset: String?

    public init(preset: String) { self.preset = preset }
    public init(asset: String) { self.asset = asset }
}

public struct Page: Identifiable, Hashable, Codable, Sendable {
    /// Datenbanken und Einträge mit Werten brauchen Version 3, mit Verknüpfungen Version 4.
    /// Tabellen im Text brauchen Version 5, Dateien Version 6, Kalender Version 7.
    public var schemaVersion: Int {
        if database?.views.contains(where: { $0.layout == .calendar || $0.dateBy != nil }) == true { return 7 }
        if blocks.contains(where: { $0.kind == .file }) { return 6 }
        if blocks.contains(where: { $0.table != nil }) { return 5 }
        if database?.properties.contains(where: { !$0.kind.isBasic }) == true || values.values.contains(where: { $0.kind == .relation }) {
            return 4
        }
        return database == nil && values.isEmpty ? 2 : 3
    }

    public var id: UUID
    public var parentID: UUID?
    public var title: String
    public var revision: UUID
    public var icon: String?
    public var cover: PageCover?
    public var isFavorite: Bool
    /// Reihenfolge unter Geschwistern. Bei Gleichstand entscheiden Titel und ID.
    public var position: Double
    public var trashedAt: Date?
    public var blocks: [Block]
    /// Macht die Seite zur Datenbank. Ihre Unterseiten sind die Einträge.
    public var database: Database?
    /// Werte dieses Eintrags nach Eigenschafts-ID, auch zu Spalten, die es hier nicht (mehr) gibt.
    public var values: [UUID: PropertyValue] = [:]

    /// Eine neue Seite beginnt mit einem leeren Absatz, damit Return im Titel ein Ziel hat.
    public init(
        id: UUID = UUID(), parentID: UUID? = nil, title: String = "",
        revision: UUID = UUID(), position: Double = 0, blocks: [Block] = [Block()]
    ) {
        self.id = id
        self.parentID = parentID
        self.title = title
        self.revision = revision
        isFavorite = false
        self.position = position
        self.blocks = blocks
    }

    public static func conflictTitle(for title: String, suffix: String) -> String {
        title.isEmpty ? suffix : "\(title) (\(suffix))"
    }

    /// Fachlicher Vergleich ohne die Revision.
    public func hasSameContent(as other: Page) -> Bool {
        var copy = other
        copy.revision = revision
        return self == copy
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case schemaVersion, id, parentID, title, revision, icon, cover, favorite, position, trashedAt, blocks, database, values
    }

    static let fieldNames = Set(CodingKeys.allCases.map(\.rawValue))

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        parentID = try container.decodeIfPresent(UUID.self, forKey: .parentID)
        title = try container.decode(String.self, forKey: .title)
        revision = try container.decode(UUID.self, forKey: .revision)
        icon = try container.decodeIfPresent(String.self, forKey: .icon)
        cover = try container.decodeIfPresent(PageCover.self, forKey: .cover)
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        position = try container.decodeIfPresent(Double.self, forKey: .position) ?? 0
        trashedAt = try container.decodeIfPresent(Date.self, forKey: .trashedAt)
        blocks = try container.decode([Block].self, forKey: .blocks)
        database = try container.decodeIfPresent(Database.self, forKey: .database)
        try database?.validate()
        for (key, value) in try container.decodeIfPresent([String: PropertyValue].self, forKey: .values) ?? [:] {
            guard let id = UUID(uuidString: key), values.updateValue(value, forKey: id) == nil else {
                throw PageFormatError.invalidValue("values")
            }
        }
        guard cover?.asset.map(AssetName.isValid) ?? true else { throw PageFormatError.invalidValue("cover") }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        // parentID steht laut Format auch als null in der Datei.
        try container.encode(parentID, forKey: .parentID)
        try container.encode(title, forKey: .title)
        try container.encode(revision, forKey: .revision)
        try container.encodeIfPresent(icon, forKey: .icon)
        try container.encodeIfPresent(cover, forKey: .cover)
        if isFavorite { try container.encode(true, forKey: .favorite) }
        try container.encode(position, forKey: .position)
        try container.encodeIfPresent(trashedAt, forKey: .trashedAt)
        try container.encode(blocks, forKey: .blocks)
        try container.encodeIfPresent(database, forKey: .database)
        if !values.isEmpty {
            try container.encode(Dictionary(uniqueKeysWithValues: values.map { ($0.key.uuidString, $0.value) }), forKey: .values)
        }
    }
}

public struct WorkspaceManifest: Codable, Equatable, Sendable {
    /// Unabhängig von der Version der Seitendateien.
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var workspaceID: UUID

    public init(workspaceID: UUID = UUID()) {
        schemaVersion = Self.currentSchemaVersion
        self.workspaceID = workspaceID
    }
}
