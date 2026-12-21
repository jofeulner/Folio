import Foundation

public struct ImportWarning: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        case unreadable, tooLarge, symbolicLink
        /// Keine Seite nennt diese Datei.
        case unreferenced
        /// Link auf eine Datei oder Seite, die nicht zur Quelle gehört.
        case missingTarget(String)
    }

    public let path: String
    public let reason: Reason
}

/// Vollständiges Ergebnis des Lesens. Bis hierhin ist nichts geschrieben.
public struct ImportPlan: Sendable {
    /// Eltern vor Kindern. Oberste Seiten hängen an `rootID`.
    public let pages: [Page]
    public let rootID: UUID
    /// Vorläufiger Dateiname in den Seiten und die Quelldatei dazu.
    public let assets: [String: URL]
    public let warnings: [ImportWarning]
    public let isNotion: Bool
    /// Entpacktes Archiv, nach dem Import zu löschen.
    public let temporaryFolder: URL?

    public var databaseCount: Int { pages.count { $0.database != nil } }
    public var imageCount: Int { assetCount(.image) }
    public var fileCount: Int { assetCount(.file) }
    private func assetCount(_ kind: BlockKind) -> Int {
        Set(pages.flatMap(\.blocks).compactMap { $0.kind == kind ? $0.asset : nil }).count
    }
    public var pageCount: Int { pages.count - databaseCount }
}

public struct ImportOptions: Sendable {
    public var untitled = "Ohne Titel"
    public var tableName = "Tabelle"
    public var boardName = "Board"
    public var temporaryRoot = FileManager.default.temporaryDirectory
    public var maximumTextSize = 20_000_000
    public var maximumAssetSize = 200_000_000

    public init() {}
}

public enum ImportReader {
    /// Liest Ordner, Markdown-Dateien und ZIP-Archive. Die Quelle wird nur gelesen.
    public static func plan(_ sources: [URL], options: ImportOptions = ImportOptions()) throws -> ImportPlan {
        let reader = Reader(options: options)
        do {
            return try reader.plan(sources)
        } catch {
            if let folder = reader.temporaryFolder { try? FileManager.default.removeItem(at: folder) }
            throw error
        }
    }
}

private final class Node {
    enum Source { case text(URL), database(URL), folder }

    let id = UUID()
    let source: Source
    /// Dateiname ohne Endung und bei Notion ohne ID.
    let name: String
    let path: String
    var title: String
    weak var parent: Node?
    var children: [Node] = []
    var body = ""
    var frontMatter: String?
    /// Zeilen "Eigenschaft: Wert" einer Eintragsdatei.
    var header: [(name: String, value: String)] = []
    var blocks: [Block] = []
    var database: Database?
    var values: [UUID: PropertyValue] = [:]

    init(source: Source, name: String, path: String) {
        self.source = source
        self.name = name
        self.path = path
        title = name
    }
}

private final class Reader {
    private let options: ImportOptions
    private let files = FileManager.default
    private(set) var temporaryFolder: URL?
    private var warnings: [ImportWarning] = []
    /// Normalisierter Pfad zu Seite oder Bild. Nur was hier steht, ist aus Links erreichbar.
    private var nodes: [String: Node] = [:]
    private var images: [String: URL] = [:]
    /// Alles, was weder Seite noch Bild ist.
    private var attachments: [String: URL] = [:]
    private var assetsByName: [String: URL] = [:]
    private var nodesByName: [String: Node] = [:]
    private var nodesByNotionID: [String: Node] = [:]
    private var assets: [String: URL] = [:]
    private var assetNames: [URL: String] = [:]
    private var isNotion = false
    private var root = ""

    init(options: ImportOptions) { self.options = options }

    func plan(_ sources: [URL]) throws -> ImportPlan {
        var urls: [URL] = []
        for source in sources {
            if source.pathExtension.lowercased() == "zip" { urls += try unpack(source) } else { urls.append(source) }
        }
        // Ein einzelner Ordner ist nur die Verpackung, sein Inhalt gehört direkt unter die Importseite.
        while urls.count == 1, isDirectory(urls[0]) {
            root = urls[0].path
            urls = try contents(of: urls[0])
        }
        let top = try build(urls)

        for node in all(top) {
            try Task.checkCancellation()
            for name in [node.name, node.title] where nodesByName[name.lowercased()] == nil { nodesByName[name.lowercased()] = node }
        }
        for node in all(top) {
            try Task.checkCancellation()
            if case .database(let url) = node.source { try fillDatabase(node, url) }
        }
        let rootID = UUID()
        for node in all(top) {
            try Task.checkCancellation()
            parse(node)
        }
        for url in (Array(images.values) + attachments.values).sorted(by: { $0.path < $1.path }) where assetNames[url] == nil { warn(url, .unreferenced) }
        var pages: [Page] = []
        func add(_ siblings: [Node], parent: UUID) {
            for (index, node) in siblings.enumerated() {
                var page = Page(id: node.id, parentID: parent, title: node.title, position: Double(index + 1))
                if !node.blocks.isEmpty { page.blocks = node.blocks }
                page.database = node.database
                page.values = node.values
                pages.append(page)
                add(node.database == nil ? ordered(node.children, by: node.blocks) : node.children, parent: node.id)
            }
        }
        add(top, parent: rootID)
        return ImportPlan(
            pages: pages, rootID: rootID, assets: assets, warnings: warnings, isNotion: isNotion, temporaryFolder: temporaryFolder
        )
    }

    // MARK: Dateien

    private func unpack(_ archive: URL) throws -> [URL] {
        if temporaryFolder == nil {
            temporaryFolder = options.temporaryRoot.appending(path: "FolioImport-\(UUID().uuidString)", directoryHint: .isDirectory)
        }
        let folder = temporaryFolder!.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try ArchiveExtractor.extract(archive, to: folder)
        // Große Notion-Exporte enthalten weitere Archive. Eine Ebene genügt.
        var result: [URL] = []
        for item in try contents(of: folder) {
            if item.pathExtension.lowercased() == "zip" {
                let inner = temporaryFolder!.appending(path: UUID().uuidString, directoryHint: .isDirectory)
                try ArchiveExtractor.extract(item, to: inner)
                result += try contents(of: inner)
            } else {
                result.append(item)
            }
        }
        return result
    }

    private func contents(of folder: URL) throws -> [URL] {
        try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
            .filter { !$0.lastPathComponent.hasPrefix(".") && $0.lastPathComponent != "__MACOSX" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func isDirectory(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink != true
    }

    private func relative(_ url: URL) -> String {
        let path = url.path
        if !root.isEmpty, path.hasPrefix(root + "/") { return String(path.dropFirst(root.count + 1)) }
        guard let folder = temporaryFolder?.path, path.hasPrefix(folder + "/") else { return url.lastPathComponent }
        return path.dropFirst(folder.count + 1).split(separator: "/").dropFirst().joined(separator: "/")
    }

    private func key(_ url: URL) -> String { url.standardizedFileURL.path.precomposedStringWithCanonicalMapping.lowercased() }

    private func warn(_ url: URL, _ reason: ImportWarning.Reason) { warnings.append(ImportWarning(path: relative(url), reason: reason)) }

    private func size(_ url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }

    private func read(_ url: URL) -> String? {
        guard size(url) <= options.maximumTextSize else { warn(url, .tooLarge); return nil }
        guard let data = try? Data(contentsOf: url) else { warn(url, .unreadable); return nil }
        let isUTF16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        guard let text = isUTF16 ? String(data: data, encoding: .utf16) : String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
        else { warn(url, .unreadable); return nil }
        return (text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// "Titel 0123…" von Notion in Titel und ID.
    private func split(_ base: String) -> (name: String, id: String?) {
        guard let match = base.wholeMatch(of: /(.*?) ?([0-9a-f]{32})/) else { return (base, nil) }
        return (String(match.1), String(match.2))
    }

    // MARK: Seitenbaum

    private static let imageTypes: Set = ["png", "jpg", "jpeg", "gif", "heic", "webp", "tif", "tiff", "bmp", "svg"]

    private func addAsset(_ url: URL) {
        guard size(url) <= options.maximumAssetSize else { return warn(url, .tooLarge) }
        if Self.imageTypes.contains(url.pathExtension.lowercased()) { images[key(url)] = url } else { attachments[key(url)] = url }
        let name = url.lastPathComponent.precomposedStringWithCanonicalMapping.lowercased()
        if assetsByName[name] == nil { assetsByName[name] = url }
    }

    private func build(_ urls: [URL]) throws -> [Node] {
        try Task.checkCancellation()
        var result: [Node] = []
        var byBase: [String: Node] = [:]
        var folders: [URL] = [], texts: [URL] = [], tables: [String: [URL]] = [:]
        for url in urls {
            if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { warn(url, .symbolicLink); continue }
            if isDirectory(url) { folders.append(url); continue }
            switch url.pathExtension.lowercased() {
            case "md", "markdown": texts.append(url)
            case "csv":
                let base = url.deletingPathExtension().lastPathComponent
                tables[base.hasSuffix("_all") ? String(base.dropLast(4)) : base, default: []].append(url)
            case "html" where url.lastPathComponent == "index.html": break // Inhaltsverzeichnis von Notion
            default: addAsset(url)
            }
        }
        func add(_ node: Node, _ base: String, _ id: String?) {
            result.append(node)
            byBase[base] = node
            if let id {
                isNotion = true
                nodesByNotionID[id] = node
            }
        }
        for (base, variants) in tables.sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedAscending }) {
            let (name, id) = split(base)
            // "_all" enthält alle Einträge, die andere Datei nur die der ersten Ansicht.
            let best = variants.first { $0.deletingPathExtension().lastPathComponent.hasSuffix("_all") } ?? variants[0]
            guard id != nil || variants.count > 1 else { addAsset(best); continue }
            let node = Node(source: .database(best), name: name, path: relative(best))
            for url in variants { nodes[key(url)] = node }
            add(node, base, id)
        }
        for url in texts {
            guard let text = read(url) else { continue }
            let base = url.deletingPathExtension().lastPathComponent
            let (name, id) = split(base)
            let node = Node(source: .text(url), name: name, path: relative(url))
            load(text, into: node, isNotion: id != nil)
            nodes[key(url)] = node
            if let database = byBase[base] {
                // Notion legt zu einer ganzseitigen Datenbank eine meist leere Seite an.
                if node.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, node.frontMatter == nil {
                    database.title = node.title
                    nodes[key(url)] = database
                } else {
                    result.append(node)
                }
                continue
            }
            add(node, base, id)
        }
        for url in folders {
            let base = url.lastPathComponent
            let (name, id) = split(base)
            let children = try build(try contents(of: url))
            guard !children.isEmpty else { continue }
            let similar = result.filter { $0.name == name }
            let owner = byBase[base] ?? (id == nil && similar.count == 1 ? similar[0] : nil)
            let node = owner ?? Node(source: .folder, name: name, path: relative(url))
            if owner == nil { result.append(node) }
            node.children += children
            for child in children { child.parent = node }
        }
        return result
    }

    private func load(_ text: String, into node: Node, isNotion: Bool) {
        let parts = MarkdownDocument.splitFrontMatter(text)
        node.frontMatter = parts.rest
        node.body = parts.body
        if let title = parts.title { node.title = title }
        // Notion kürzt lange Dateinamen, die Überschrift ist vollständig. Sonst zählt der Dateiname.
        let lines = node.body.components(separatedBy: "\n")
        guard let first = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }), lines[first].hasPrefix("# ") else { return }
        let heading = lines[first].dropFirst(2).trimmingCharacters(in: .whitespaces)
        if isNotion, parts.title == nil, !heading.isEmpty { node.title = heading }
        if heading == node.title { node.body = lines[(first + 1)...].joined(separator: "\n") }
    }

    private func all(_ nodes: [Node]) -> [Node] { nodes.flatMap { [$0] + all($0.children) } }

    /// Unterseiten in der Reihenfolge, in der die Seite sie nennt, der Rest dahinter.
    private func ordered(_ children: [Node], by blocks: [Block]) -> [Node] {
        var rank: [UUID: Int] = [:]
        for block in blocks {
            for id in [block.pageID].compactMap({ $0 }) + block.contents.flatMap(\.marks).compactMap(\.linkedPageID) where rank[id] == nil { rank[id] = rank.count }
        }
        return children.enumerated().sorted { (rank[$0.element.id] ?? Int.max, $0.offset) < (rank[$1.element.id] ?? Int.max, $1.offset) }.map(\.element)
    }

    // MARK: Datenbanken

    private func fillDatabase(_ node: Node, _ url: URL) throws {
        guard let text = read(url) else {
            node.database = Database(properties: [], views: [SavedView(name: options.tableName, layout: .table)])
            return
        }
        var rows = CSVParser.rows(text)
        let names = rows.isEmpty ? [] : Array(rows.removeFirst().dropFirst())
        for child in node.children { splitHeader(of: child, names: names) }

        let lines = rows.map { row in
            (title: row[0].trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " "),
             values: names.indices.map { $0 + 1 < row.count ? row[$0 + 1] : "" })
        }
        // Bei gleichen Titeln bekommt die Zeile die Datei, mit der sie die meisten Werte teilt.
        var pairs: [(row: Int, child: Int, score: Int)] = []
        var byTitle: [String: [Int]] = [:]
        for (index, child) in node.children.enumerated() {
            for title in Set([child.title, child.name]) { byTitle[title, default: []].append(index) }
        }
        for (row, line) in lines.enumerated() {
            for child in byTitle[line.title] ?? [] { pairs.append((row, child, matches(node.children[child], names, line.values))) }
        }
        var fileOfRow: [Int: Int] = [:], used: Set<Int> = []
        for pair in pairs.sorted(by: { ($1.score, $0.row, $0.child) < ($0.score, $1.row, $1.child) })
        where fileOfRow[pair.row] == nil && !used.contains(pair.child) {
            fileOfRow[pair.row] = pair.child
            used.insert(pair.child)
        }
        var entries: [(node: Node, values: [String])] = lines.enumerated().map { row, line in
            let entry = fileOfRow[row].map { node.children[$0] } ?? Node(source: .folder, name: line.title, path: node.path)
            entry.title = line.title
            entry.parent = node
            return (entry, line.values)
        }
        // Dateien ohne Zeile, etwa weil ein Filter sie aus der CSV hielt.
        for (index, child) in node.children.enumerated() where !used.contains(index) {
            let header = Dictionary(child.header.map { ($0.name, $0.value) }) { first, _ in first }
            entries.append((child, names.map { header[$0] ?? "" }))
        }
        node.children = entries.map(\.node)

        var properties: [DatabaseProperty] = []
        for (index, name) in names.enumerated() {
            let column = ColumnInference.column(named: name, values: entries.map { $0.values[index] })
            properties.append(column.property)
            for (entry, value) in zip(entries, column.values) { entry.node.values[column.property.id] = value }
        }
        var views = [SavedView(name: options.tableName, layout: .table)]
        if let select = properties.first(where: { $0.kind == .select }) {
            views.append(SavedView(name: options.boardName, layout: .board, groupBy: select.id))
        }
        node.database = Database(properties: properties, views: views)
    }

    /// Trennt die Eigenschaften ab, die Notion oben in jede Eintragsdatei schreibt.
    private func splitHeader(of node: Node, names: [String]) {
        var lines = node.body.components(separatedBy: "\n")[...]
        let original = lines
        while lines.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeFirst() }
        while let line = lines.first, let colon = line.range(of: ": ") ?? (line.hasSuffix(":") ? line.range(of: ":", options: .backwards) : nil),
              names.contains(String(line[..<colon.lowerBound])) {
            node.header.append((String(line[..<colon.lowerBound]), String(line[colon.upperBound...])))
            lines.removeFirst()
        }
        // Steht direkt darunter Text, gehört er vielleicht zu einem mehrzeiligen Wert. Er bleibt im Text erhalten.
        node.body = (node.header.isEmpty ? original : lines).joined(separator: "\n")
    }

    private func matches(_ node: Node, _ names: [String], _ values: [String]) -> Int {
        zip(names, values).count { name, value in !value.isEmpty && node.header.contains { $0.name == name && $0.value == value } }
    }

    // MARK: Text

    private func parse(_ node: Node) {
        guard case .text(let url) = node.source else { return }
        var found: [Block] = []
        let folder = url.deletingLastPathComponent()
        /// Merkt die Datei für einen Block vor. Der Text entfällt später, wenn er nur ihren Namen nennt und allein steht.
        func attach(_ url: URL, _ label: RichText) -> RichText {
            let block = self.assetBlock(url, label: label.text)
            found.append(block)
            let base = url.deletingPathExtension().lastPathComponent
            guard [block.text, url.lastPathComponent, base].contains(label.text) else { return label }
            return label.setting(.link, value: Self.attachedMark, in: 0..<label.length)
        }
        let inline = InlineMarkdown(
            link: { target, label in
                if !InlineMarkdown.isWebAddress(target), let path = self.resolve(target, from: folder),
                   let url = self.images[self.key(path)] ?? self.attachments[self.key(path)] { return attach(url, label) }
                return self.link(target, label, from: folder, node: node)
            },
            wikiLink: { target, alias, isEmbed in
                let raw = target.trimmingCharacters(in: .whitespaces)
                let name = String(raw.split(separator: "#", omittingEmptySubsequences: false)[0])
                let last = name.split(separator: "/").last.map(String.init) ?? name
                if let url = self.assetsByName[last.precomposedStringWithCanonicalMapping.lowercased()] {
                    if !isEmbed { return attach(url, RichText(alias ?? url.lastPathComponent)) }
                    found.append(self.assetBlock(url, label: ""))
                    return RichText()
                }
                let base = last.lowercased().hasSuffix(".md") ? String(last.dropLast(3)) : last
                let exact = self.nodes[self.key(URL(filePath: self.root).appending(path: name + (name.lowercased().hasSuffix(".md") ? "" : ".md")))]
                // Ein leerer Name meint eine Überschrift derselben Seite.
                if let page = name.isEmpty ? nil : exact ?? self.nodesByName[base.lowercased()] { return self.mention(page, label: alias) }
                if !name.isEmpty { self.warnings.append(ImportWarning(path: node.path, reason: .missingTarget(raw))) }
                return RichText((isEmbed ? "![[" : "[[") + target + (alias.map { "|" + $0 } ?? "") + "]]")
            },
            image: { target, alt in
                if InlineMarkdown.isWebAddress(target) { return self.webLink(target, RichText(alt.isEmpty ? target : alt)) }
                let path = self.resolve(target, from: folder)
                guard let path, let url = self.images[self.key(path)] ?? self.attachments[self.key(path)] else {
                    self.warnings.append(ImportWarning(path: node.path, reason: .missingTarget(target)))
                    return RichText(alt.isEmpty ? target : "\(alt) (\(target))")
                }
                found.append(self.assetBlock(url, label: alt))
                return RichText()
            }
        )
        let document = MarkdownDocument(inline: inline, takeImages: {
            defer { found = [] }
            return found
        })
        node.blocks = document.blocks(from: node.body).compactMap { block in
            var block = block
            if block.kind == .paragraph, block.content.marks.count == 1, block.content.marks[0].value == Self.attachedMark,
               block.content.marks[0].length == block.content.length { return nil }
            func clean(_ content: RichText) -> RichText { RichText(content.text, marks: content.marks.filter { $0.value != Self.attachedMark }) }
            block.content = clean(block.content)
            for cell in block.table?.cells ?? [] { block.table?[cell.id] = clean(cell.content) }
            // Eine Zeile nur mit dem Link auf eine eigene Unterseite ist in Notion ein Seitenblock.
            guard block.kind == .paragraph, let mark = block.content.marks.first, block.content.marks.count == 1, mark.length == block.content.length,
                  let id = mark.linkedPageID, node.children.contains(where: { $0.id == id }) else { return block }
            var page = Block(kind: .page, indent: block.indent)
            page.pageID = id
            return page
        }
        if let yaml = node.frontMatter {
            var block = Block(kind: .code, text: yaml)
            block.language = "yaml"
            node.blocks.insert(block, at: 0)
        }
    }

    private func resolve(_ target: String, from folder: URL) -> URL? {
        let path = target.split(whereSeparator: { $0 == "#" || $0 == "?" }).first.map(String.init) ?? ""
        guard !path.isEmpty, !target.hasPrefix("#") else { return nil }
        let decoded = path.removingPercentEncoding ?? path
        return decoded.hasPrefix("/") ? URL(filePath: root + decoded) : folder.appending(path: decoded)
    }

    private func link(_ target: String, _ label: RichText, from folder: URL, node: Node) -> RichText {
        if InlineMarkdown.isWebAddress(target) {
            if let url = URL(string: target), let host = url.host()?.lowercased(),
               host == "notion.so" || host.hasSuffix(".notion.so") || host.hasSuffix(".notion.site") || host == "app.notion.com",
               let id = url.lastPathComponent.replacingOccurrences(of: "-", with: "").firstMatch(of: /[0-9a-f]{32}$/),
               let page = nodesByNotionID[String(id.0)] { return mention(page, label: label.text) }
            return webLink(target, label)
        }
        // Sprungmarke auf derselben Seite
        if target.hasPrefix("#") { return label }
        if let path = resolve(target, from: folder), let page = nodes[key(path)] ?? nodes[key(path) + ".md"] { return mention(page, label: label.text) }
        warnings.append(ImportWarning(path: node.path, reason: .missingTarget(target)))
        // Das Ziel bleibt lesbar, auch wenn es nicht übernommen wurde.
        return label.text == target ? label : label + RichText(" (\(target.removingPercentEncoding ?? target))")
    }

    private func webLink(_ target: String, _ label: RichText) -> RichText {
        let text = label.length == 0 ? RichText(target) : label
        return text.setting(.link, value: target, in: 0..<text.length)
    }

    /// Ein Verweis zeigt immer den Titel. Eine abweichende Beschriftung bleibt deshalb davor stehen.
    private func mention(_ page: Node, label: String?) -> RichText {
        let title = page.title.isEmpty ? options.untitled : page.title
        let link = RichText(title).setting(.link, value: PageLink.address(page.id), in: 0..<(title as NSString).length)
        guard let label = label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty,
              ![title, page.name, page.name + ".md"].contains(label) else { return link }
        return RichText(label + " (") + link + RichText(")")
    }

    private static let attachedMark = "folio:attached"

    private func assetBlock(_ url: URL, label: String) -> Block {
        let name = assetNames[url] ?? "import-\(assetNames.count + 1).\(url.pathExtension.lowercased())"
        assetNames[url] = name
        assets[name] = url
        let file = url.lastPathComponent
        let isImage = images[key(url)] != nil
        var block: Block
        if isImage {
            block = Block(kind: .image, text: [file, url.deletingPathExtension().lastPathComponent].contains(label) ? "" : label)
        } else {
            // Ein Export aus Folio nennt den ursprünglichen Namen nur in der Beschriftung.
            let isName = !url.pathExtension.isEmpty && label.lowercased().hasSuffix("." + url.pathExtension.lowercased())
            block = Block(kind: .file, text: isName ? label : file)
            block.fileSize = size(url)
        }
        block.asset = name
        return block
    }
}
