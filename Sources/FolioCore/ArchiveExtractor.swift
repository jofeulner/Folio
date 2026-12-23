import Foundation

public enum ImportError: Error, Equatable, Sendable {
    case unreadableArchive
    /// The archive wants to write outside its folder.
    case unsafeArchive
    case archiveTooLarge
    case diskFull
}

/// Unpacks ZIP files with the tools of macOS, after checking the table of contents.
enum ArchiveExtractor {
    /// Space that extraction leaves free, so that pages can still be saved.
    private static let reserve = 500_000_000

    /// Returns the size of the extracted files.
    @discardableResult
    static func extract(_ archive: URL, to folder: URL, sizeLimit: Int = ImportOptions().maximumUnpackedSize) throws -> Int {
        let names = try run("/usr/bin/unzip", ["-Z1", archive.path])
        for name in names.split(separator: "\n") where name.hasPrefix("/") || name.split(whereSeparator: { "/\\".contains($0) }).contains("..") {
            throw ImportError.unsafeArchive
        }
        // A link in the archive could redirect later files to the outside.
        let list = try run("/usr/bin/unzip", ["-Z", "-s", archive.path])
        if list.split(separator: "\n").contains(where: { $0.hasPrefix("l") }) { throw ImportError.unsafeArchive }
        guard let total = try run("/usr/bin/unzip", ["-Z", "-t", archive.path]).firstMatch(of: /([0-9]+) bytes uncompressed/)
            .flatMap({ Int($0.1) }) else { throw ImportError.unreadableArchive }
        guard total <= sizeLimit else { throw ImportError.archiveTooLarge }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try unpack(archive, to: folder, sizeLimit: sizeLimit)
    }

    /// The table of contents can claim any size, so the files themselves are measured while they appear.
    private static func unpack(_ archive: URL, to folder: URL, sizeLimit: Int) throws -> Int {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, folder.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        do {
            while process.isRunning {
                try Task.checkCancellation()
                let start = ContinuousClock.now
                guard try size(of: folder) <= sizeLimit else { throw ImportError.archiveTooLarge }
                let free = try? URL(filePath: folder.path).resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
                guard free ?? reserve >= reserve else { throw ImportError.diskFull }
                // Measuring many files takes longer, so it also happens less often.
                Thread.sleep(forTimeInterval: max(0.03, (ContinuousClock.now - start) / .seconds(1)))
            }
        } catch {
            process.terminate()
            process.waitUntilExit()
            throw error
        }
        process.waitUntilExit()
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else { throw ImportError.unreadableArchive }
        let total = try size(of: folder)
        guard total <= sizeLimit else { throw ImportError.archiveTooLarge }
        return total
    }

    /// Also finds links that the listing did not show as such.
    private static func size(of folder: URL) throws -> Int {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .fileSizeKey, .totalFileAllocatedSizeKey]
        // What cannot be read cannot be measured either. Other errors come from files that vanish in the meantime.
        var isBlocked = false
        guard let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys), errorHandler: { _, error in
            if (error as? CocoaError)?.code == .fileReadNoPermission { isBlocked = true }
            return !isBlocked
        }) else { return 0 }
        var total = 0
        for case let url as URL in items {
            // Temporary files can vanish while they are being measured.
            guard let values = try? url.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true { throw ImportError.unsafeArchive }
            total += max(values.fileSize ?? 0, values.totalFileAllocatedSize ?? 0)
        }
        if isBlocked { throw ImportError.unsafeArchive }
        return total
    }

    /// Archives can contain folders that nobody may open, not even to delete them.
    static func remove(_ folder: URL) {
        let files = FileManager.default
        if (try? files.removeItem(at: folder)) != nil { return }
        func unlock(_ url: URL) {
            // Attributes describe a link itself, so this never leaves the folder.
            guard (try? files.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeDirectory else { return }
            try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            for name in (try? files.contentsOfDirectory(atPath: url.path)) ?? [] { unlock(url.appending(path: name)) }
        }
        unlock(folder)
        try? files.removeItem(at: folder)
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
