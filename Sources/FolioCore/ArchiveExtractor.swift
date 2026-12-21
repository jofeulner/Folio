import Foundation

public enum ImportError: Error, Equatable, Sendable {
    case unreadableArchive
    /// Das Archiv will außerhalb seines Ordners schreiben.
    case unsafeArchive
    case archiveTooLarge
}

/// Entpackt ZIP-Dateien mit den Werkzeugen von macOS, nach einer Prüfung des Inhaltsverzeichnisses.
enum ArchiveExtractor {
    static let sizeLimit = 10_000_000_000

    static func extract(_ archive: URL, to folder: URL, sizeLimit: Int = sizeLimit) throws {
        let names = try run("/usr/bin/unzip", ["-Z1", archive.path])
        for name in names.split(separator: "\n") where name.hasPrefix("/") || name.split(whereSeparator: { "/\\".contains($0) }).contains("..") {
            throw ImportError.unsafeArchive
        }
        // Ein Verweis im Archiv könnte spätere Dateien nach außen lenken.
        let list = try run("/usr/bin/unzip", ["-Z", "-s", archive.path])
        if list.split(separator: "\n").contains(where: { $0.hasPrefix("l") }) { throw ImportError.unsafeArchive }
        guard let total = try run("/usr/bin/unzip", ["-Z", "-t", archive.path]).firstMatch(of: /([0-9]+) bytes uncompressed/)
            .flatMap({ Int($0.1) }) else { throw ImportError.unreadableArchive }
        guard total <= sizeLimit else { throw ImportError.archiveTooLarge }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try run("/usr/bin/ditto", ["-x", "-k", archive.path, folder.path])
    }

    private static func run(_ tool: String, _ arguments: [String]) throws -> String {
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ImportError.unreadableArchive }
        return String(decoding: data, as: UTF8.self)
    }
}
