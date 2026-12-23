import AppKit
import FolioCore
import UniformTypeIdentifiers

@MainActor
enum Panels {
    static func chooseWorkspace(for model: WorkspaceModel) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = L("Ordner auswählen")
        panel.message = L("Wähle einen leeren Ordner oder einen vorhandenen Folio-Workspace, lokal oder in iCloud Drive.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.open(folder: url) }
    }

    static func chooseImport(for model: WorkspaceModel) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.zip, .commaSeparatedText] + ["md", "markdown"].compactMap { UTType(filenameExtension: $0) }
        panel.prompt = L("Auswählen")
        panel.message = L("Wähle einen Notion-Export (ZIP), einen Ordner mit Markdown-Dateien oder einzelne Markdown- und CSV-Dateien.")
        guard panel.runModal() == .OK else { return }
        model.prepareImport(panel.urls)
    }

    /// Passes on the content and file extension of the chosen image.
    static func chooseImage(for model: WorkspaceModel, _ use: @escaping @MainActor (Data, String) async -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = L("Bild auswählen")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await readImage(url, for: model, use) }
    }

    static func readImage(_ url: URL, for model: WorkspaceModel, _ use: @MainActor (Data, String) async -> Void) async {
        let data = await Task.detached { try? Data(contentsOf: url) }.value
        guard let data, NSImage(data: data) != nil else {
            model.errorMessage = L("Diese Datei ist kein lesbares Bild.")
            return
        }
        await use(data, url.pathExtension.isEmpty ? "img" : url.pathExtension)
    }

    static func chooseFiles(for model: WorkspaceModel, block: UUID, of id: UUID) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.prompt = L("Anhängen")
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { await model.addFiles(urls, .into(block), of: id) }
    }

    static func saveFile(_ block: Block, from model: WorkspaceModel) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = WorkspaceModel.fileName(of: block)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.saveFile(block, to: url) }
    }

    static func exportCSV(_ id: UUID, from model: WorkspaceModel) {
        guard let page = model.page(id), page.database != nil else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = fileName(for: page) + ".csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try writeCSV(id, to: url, from: model) } catch { model.errorMessage = describe(error) }
    }

    /// Writes the current view.
    static func writeCSV(_ id: UUID, to url: URL, from model: WorkspaceModel, locale: Locale = .current) throws {
        model.commitCell()
        guard let database = model.page(id)?.database, let view = model.currentView(of: id) else { return }
        let table = CSVExporter.table(
            database: database, view: view, entries: model.entries(of: id), index: model.pageIndex, titleColumn: L("Name"), locale: locale
        )
        // Excel only recognizes UTF-8 by the byte order mark.
        try Data(("\u{FEFF}" + table).utf8).write(to: url, options: .atomic)
    }

    private static func fileName(for page: Page) -> String {
        let name = displayTitle(page.title).components(separatedBy: CharacterSet(charactersIn: "/:\n<>")).joined(separator: "-")
        return String(name.prefix(80))
    }

    static func exportMarkdown(_ id: UUID, from model: WorkspaceModel) {
        guard let page = model.page(id) else { return }
        let panel = NSSavePanel()
        if let markdown = UTType(filenameExtension: "md") { panel.allowedContentTypes = [markdown] }
        panel.nameFieldStringValue = fileName(for: page) + ".md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let missing = try await writeMarkdown(page, to: url, from: model)
                if !missing.isEmpty {
                    model.errorMessage = L("Die Seite ist exportiert, aber diese Dateien fehlen oder sind noch nicht geladen: \(missing.joined(separator: ", "))")
                }
            } catch {
                model.errorMessage = describe(error)
            }
        }
    }

    /// Images and files go into a folder next to the file. Existing files in it stay untouched.
    /// Returns the names of those that could not be copied.
    @discardableResult
    static func writeMarkdown(_ page: Page, to url: URL, from model: WorkspaceModel) async throws -> [String] {
        let folderName = url.deletingPathExtension().lastPathComponent
            .components(separatedBy: CharacterSet(charactersIn: "<>")).joined(separator: "-") + "-Dateien"
        let folder = url.deletingLastPathComponent().appending(path: folderName, directoryHint: .isDirectory)
        var missing: [String] = [], seen: Set<String> = []
        for block in page.blocks where block.kind == .image || block.kind == .file {
            guard let asset = block.asset, seen.insert(asset).inserted else { continue }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appending(path: asset)
            guard !FileManager.default.fileExists(atPath: target.path) else { continue }
            do { try await model.store?.copyAsset(asset, to: target) } catch { missing.append(block.kind == .file ? displayTitle(block.text) : asset) }
        }
        if let database = page.database, let view = model.currentView(of: page.id) {
            let table = MarkdownExporter.table(
                for: page, database: database, view: view, entries: model.entries(of: page.id), index: model.pageIndex,
                titleColumn: L("Name"), untitled: L("Ohne Titel")
            )
            try Data(table.utf8).write(to: url, options: .atomic)
            return missing
        }
        let properties = model.databasePage(of: page)?.database.map { database in
            database.properties.map { (name: $0.name, text: database.text(of: $0, in: page, index: model.pageIndex)) }.filter { !$0.text.isEmpty }
        } ?? []
        let text = MarkdownExporter.markdown(
            for: page, untitled: L("Ohne Titel"), assetFolder: folderName, properties: properties,
            pageTitle: { model.page($0).map { displayTitle($0.title) } }
        )
        try Data(text.utf8).write(to: url, options: .atomic)
        return missing
    }
}
