import CryptoKit
import Foundation

public enum PageFormatError: Error, Equatable, Sendable {
    case invalidJSON
    case unsupportedSchemaVersion(Int?)
    case unknownFields([String])
    case unknownBlockKind(String)
    case duplicateBlockID(UUID)
    case missingTaskState(UUID)
    case identifierMismatch
    case invalidValue(String)
}

/// Fingerabdruck der Originalbytes einer Datei.
public struct Fingerprint: Hashable, Sendable {
    public let value: String

    public init(_ data: Data) {
        value = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public enum PageCodec {
    private static let manifestFields: Set = ["schemaVersion", "workspaceID"]
    private static let coverFields: Set = ["preset", "asset"]
    private static let markFields: Set = ["start", "length", "style", "value"]

    public static func encode(_ page: Page) throws -> Data { try encoder().encode(page) }

    /// Lehnt alles ab, was beim erneuten Speichern verloren ginge. Version 1 wird im Speicher übernommen.
    public static func decode(_ data: Data) throws -> Page {
        let object = try jsonObject(data)
        let page: Page
        switch object["schemaVersion"] as? Int {
        case 1:
            page = try LegacyPage.decode(data, object: object)
        case let version? where (2...5).contains(version):
            try rejectUnknown(object, allowed: version > 2 ? Page.fieldNames : Page.fieldNames.subtracting(["database", "values"]))
            if let database = object["database"] as? [String: Any] {
                try Database.rejectUnknown(in: database) { try rejectUnknown($0, allowed: $1) }
            }
            if let cover = object["cover"] as? [String: Any] { try rejectUnknown(cover, allowed: coverFields) }
            for block in object["blocks"] as? [[String: Any]] ?? [] {
                try rejectUnknown(block, allowed: Block.fieldNames)
                for mark in block["marks"] as? [[String: Any]] ?? [] { try rejectUnknown(mark, allowed: markFields) }
                if let table = block["table"] as? [String: Any] {
                    try rejectUnknown(table, allowed: TextTable.fieldNames)
                    for cell in (table["rows"] as? [[[String: Any]]] ?? []).flatMap({ $0 }) {
                        try rejectUnknown(cell, allowed: TableCell.fieldNames)
                        for mark in cell["marks"] as? [[String: Any]] ?? [] { try rejectUnknown(mark, allowed: markFields) }
                    }
                }
                if let kind = block["kind"] as? String, BlockKind(rawValue: kind) == nil {
                    throw PageFormatError.unknownBlockKind(kind)
                }
            }
            page = try decodeValue(Page.self, from: data)
            // Neuere Felder unter einer alten Versionsnummer hat Folio nicht geschrieben.
            guard page.schemaVersion <= version else { throw PageFormatError.invalidValue("schemaVersion") }
        case let version:
            throw PageFormatError.unsupportedSchemaVersion(version)
        }
        var seen: Set<UUID> = []
        for block in page.blocks {
            guard seen.insert(block.id).inserted else { throw PageFormatError.duplicateBlockID(block.id) }
            for cell in block.table?.cells ?? [] where !seen.insert(cell.id).inserted { throw PageFormatError.duplicateBlockID(cell.id) }
            if block.kind == .task, block.checked == nil { throw PageFormatError.missingTaskState(block.id) }
        }
        return page
    }

    /// Format der Version 0.1.
    private struct LegacyPage: Decodable {
        struct LegacyBlock: Decodable {
            enum Kind: String, Decodable { case paragraph, heading, task }
            let id: UUID
            let kind: Kind
            let text: String
            let checked: Bool?
        }
        let id: UUID
        let parentID: UUID?
        let title: String
        let revision: UUID
        let blocks: [LegacyBlock]

        static func decode(_ data: Data, object: [String: Any]) throws -> Page {
            try rejectUnknown(object, allowed: ["schemaVersion", "id", "parentID", "title", "revision", "blocks"])
            for block in object["blocks"] as? [[String: Any]] ?? [] {
                try rejectUnknown(block, allowed: ["id", "kind", "text", "checked"])
                if let kind = block["kind"] as? String, LegacyBlock.Kind(rawValue: kind) == nil {
                    throw PageFormatError.unknownBlockKind(kind)
                }
            }
            let old = try decodeValue(LegacyPage.self, from: data)
            return Page(id: old.id, parentID: old.parentID, title: old.title, revision: old.revision, blocks: try old.blocks.map {
                if $0.kind == .task, $0.checked == nil { throw PageFormatError.missingTaskState($0.id) }
                let kind: BlockKind = switch $0.kind {
                case .paragraph: .paragraph
                case .heading: .heading2
                case .task: .task
                }
                return Block(id: $0.id, kind: kind, text: $0.text, checked: $0.checked)
            })
        }
    }

    static func encode(_ manifest: WorkspaceManifest) throws -> Data { try encoder().encode(manifest) }

    static func decodeManifest(_ data: Data) throws -> WorkspaceManifest {
        let object = try jsonObject(data)
        let version = object["schemaVersion"] as? Int
        guard version == WorkspaceManifest.currentSchemaVersion else {
            throw PageFormatError.unsupportedSchemaVersion(version)
        }
        try rejectUnknown(object, allowed: manifestFields)
        return try decodeValue(WorkspaceManifest.self, from: data)
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func jsonObject(_ data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PageFormatError.invalidJSON
        }
        return object
    }

    private static func rejectUnknown(_ object: [String: Any], allowed: Set<String>) throws {
        let unknown = Set(object.keys).subtracting(allowed)
        guard unknown.isEmpty else { throw PageFormatError.unknownFields(unknown.sorted()) }
    }

    private static func decodeValue<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(type, from: data)
        } catch let error as DecodingError {
            let path: [any CodingKey] = switch error {
            case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
                context.codingPath
            case .keyNotFound(let key, let context):
                context.codingPath + [key]
            @unknown default:
                []
            }
            throw PageFormatError.invalidValue(path.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: "."))
        }
    }
}
