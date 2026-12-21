import AppKit
import FolioCore
import UniformTypeIdentifiers

extension WorkspaceModel {
    enum FilePlacement {
        /// Unter dem Block. Bilder werden zu Bildblöcken.
        case after(UUID)
        /// Füllt einen leeren Dateiblock.
        case into(UUID)
    }

    /// Kopiert Dateien in den Workspace und fügt sie in einem Schritt ein.
    func addFiles(_ urls: [URL], _ placement: FilePlacement, of id: UUID) async {
        guard let store, !urls.isEmpty else { return }
        filesBeingAdded += urls.count
        defer { filesBeingAdded -= urls.count }
        var blocks: [Block] = []
        var failures: [String] = []
        for url in urls {
            do {
                var isImage = false
                if case .after = placement { isImage = await Task.detached { Self.isReadableImage(url) }.value }
                let name = try await store.addAsset(copying: url)
                var block = Block(kind: isImage ? .image : .file, text: isImage ? "" : url.lastPathComponent)
                block.asset = name
                if !isImage { block.fileSize = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize }
                blocks.append(block)
            } catch {
                failures.append("\(url.lastPathComponent): \(describe(error))")
            }
        }
        if !blocks.isEmpty {
            mutate(id) { page in
                var rest = blocks
                let anchor: UUID
                switch placement {
                case .after(let blockID): anchor = blockID
                case .into(let blockID):
                    anchor = blockID
                    // Der Block kann sich während des Kopierens geändert haben.
                    if let index = page.index(of: blockID), page.blocks[index].kind == .file, page.blocks[index].asset == nil {
                        var first = rest.removeFirst()
                        first.id = blockID
                        first.indent = page.blocks[index].indent
                        page.blocks[index] = first
                    }
                }
                for block in rest.reversed() { page.insert(block, after: anchor) }
            }
        }
        if !failures.isEmpty { errorMessage = failures.joined(separator: "\n") }
    }

    private nonisolated static func isReadableImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true && NSImage(contentsOf: url) != nil
    }

    /// Name für eine Kopie außerhalb. Der Text stammt aus der Seitendatei und darf keinen Pfad bilden.
    static func fileName(of block: Block) -> String {
        let name = block.text.components(separatedBy: CharacterSet(charactersIn: "/:\0\n")).joined(separator: "-")
        return name.isEmpty || name.hasPrefix(".") ? block.asset ?? "Datei" : String(name.suffix(200))
    }

    /// Zeigt eine Kopie. So starten Programme und Skripte nie durch einen Klick, und die Ablage bleibt unverändert.
    func previewFile(_ block: Block) async {
        guard let store, let asset = block.asset else { return }
        let folder = previewFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appending(path: Self.fileName(of: block))
            try await store.copyAsset(asset, to: copy)
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: copy.path)
            previewURL = copy
        } catch {
            try? FileManager.default.removeItem(at: folder)
            errorMessage = describeFile(error)
        }
    }

    /// Erst beim Beenden, denn aus der Vorschau heraus kann ein anderes Programm die Kopie geöffnet haben.
    func removePreviews() { try? FileManager.default.removeItem(at: previewFolder) }

    /// Schreibt den Anhang an einen gewählten Ort. Eine vorhandene Datei wird erst ersetzt, wenn die Kopie fertig ist.
    func saveFile(_ block: Block, to url: URL) async {
        guard let store, let asset = block.asset else { return }
        do {
            let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let copy = folder.appending(path: "Datei")
            try await store.copyAsset(asset, to: copy)
            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: copy)
            } else {
                try FileManager.default.moveItem(at: copy, to: url)
            }
        } catch {
            errorMessage = describeFile(error)
        }
    }

    private func describeFile(_ error: any Error) -> String {
        error as? WorkspaceError == .pageNotDownloaded
            ? L("Die Datei ist noch nicht aus iCloud geladen. Der Download wurde angefordert. Versuche es danach erneut.") : describe(error)
    }
}
