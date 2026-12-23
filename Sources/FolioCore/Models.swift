import Foundation

public enum BlockKind: String, Codable, Sendable, CaseIterable {
    case paragraph, heading1, heading2, heading3, task, bulleted, numbered, toggle
    case quote, callout, code, table, divider, image, file, page

    /// Return continues these blocks.
    public var isList: Bool { self == .task || self == .bulleted || self == .numbered || self == .toggle }
    public var hasText: Bool { self != .divider && self != .page && self != .table && self != .file }
}

/// Children are the following blocks with greater indentation.
public struct Block: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var kind: BlockKind
    public var content: RichText
    public var indent: Int
    /// Only set for tasks.
    public var checked: Bool?
    /// Only effective for toggles.
    public var isCollapsed: Bool
    public var color: BlockColor?
    public var background: BlockColor?
    /// Emoji of a callout.
    public var icon: String?
    /// File name under Assets/, for images and files. The original name of a file is in the text.
    public var asset: String?
    /// Size of an attached file in bytes.
    public var fileSize: Int?
    /// Linked subpage.
    public var pageID: UUID?
    /// Language of a code block. Unknown names are kept and not highlighted.
    public var language: String?
    /// Only set for tables.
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

    /// Far beyond any real page, but small enough to calculate with safely.
    static let maximumIndent = 10_000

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
        guard (0...Self.maximumIndent).contains(indent) else { throw PageFormatError.invalidValue("indent") }
        guard asset.map(AssetName.isValid) ?? true else { throw PageFormatError.invalidValue("asset") }
    }

    /// Writes only fields that differ from the default.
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

/// File names from page files must not lead out of the Assets folder.
public enum AssetName {
    public static func isValid(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0")
    }
}

public struct PageCover: Hashable, Codable, Sendable {
    /// Name of a built-in gradient.
    public var preset: String?
    public var asset: String?

    public init(preset: String) { self.preset = preset }
    public init(asset: String) { self.asset = asset }
}

public struct Page: Identifiable, Hashable, Codable, Sendable {
    /// Databases and entries with values need version 3, with relations version 4.
    /// Tables in the text need version 5, files version 6, calendars version 7, templates, lists and galleries version 8.
    public var schemaVersion: Int {
        if isTemplate || database?.views.contains(where: { $0.layout == .list || $0.layout == .gallery }) == true { return 8 }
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
    /// Pattern for new pages. In a database it is not an entry but a pattern for entries.
    public var isTemplate = false
    /// Order among siblings. Title and ID break ties.
    public var position: Double
    public var trashedAt: Date?
    public var blocks: [Block]
    /// Makes the page a database. Its subpages are the entries.
    public var database: Database?
    /// Values of this entry by property ID, including properties that do not exist here (any more).
    public var values: [UUID: PropertyValue] = [:]

    /// A new page starts with an empty paragraph so that Return in the title has a destination.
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

    /// Comparison of the content without the revision.
    public func hasSameContent(as other: Page) -> Bool {
        var copy = other
        copy.revision = revision
        return self == copy
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case schemaVersion, id, parentID, title, revision, icon, cover, favorite, template, position, trashedAt, blocks, database, values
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
        isTemplate = try container.decodeIfPresent(Bool.self, forKey: .template) ?? false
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
        // According to the format, parentID is also written to the file as null.
        try container.encode(parentID, forKey: .parentID)
        try container.encode(title, forKey: .title)
        try container.encode(revision, forKey: .revision)
        try container.encodeIfPresent(icon, forKey: .icon)
        try container.encodeIfPresent(cover, forKey: .cover)
        if isFavorite { try container.encode(true, forKey: .favorite) }
        if isTemplate { try container.encode(true, forKey: .template) }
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
    /// Independent of the version of the page files.
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var workspaceID: UUID

    public init(workspaceID: UUID = UUID()) {
        schemaVersion = Self.currentSchemaVersion
        self.workspaceID = workspaceID
    }
}
