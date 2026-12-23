import FolioCore
import Foundation
import Observation

enum EditorField: Hashable {
    case title
    case block(UUID)
    /// Aufbau einer Datenbank, etwa Spaltennamen und Filter.
    case database
}

/// Tastaturbefehle, die über den einzelnen Textblock hinausreichen.
enum EditorCommand: Equatable {
    case insertNewline(utf16Offset: Int)
    case deleteBackwardAtStart
    case moveUp(atEdge: Bool)
    case moveDown(atEdge: Bool)
    case cancel
    case indent
    case outdent
    case moveBlock(by: Int)
    case duplicate
    case toggleChecked
    case toggleStyle(TextStyle, NSRange)
    case setLink(String, NSRange)
    /// Vom Text zu ganzen Blöcken wechseln, mit dem Nachbarn darüber (-1) oder darunter (1).
    case extendSelection(by: Int)
    case selectAllBlocks
}

/// Markierter Text, zu dem die Formatleiste gehört.
struct TextSelection: Equatable {
    let pageID: UUID
    let blockID: UUID
    let range: NSRange
    /// Lage im Textfeld des Blocks.
    let rect: CGRect
}

/// Markierte Blöcke, alles zwischen zwei Enden samt Unterblöcken.
struct BlockSelection: Equatable {
    var pageID: UUID
    var anchor: UUID
    var head: UUID
    /// Unterscheidet eine neue Markierung von einer geänderten.
    let serial: Int
}

struct CellEdit: Equatable {
    let pageID: UUID
    /// nil steht für den Titel.
    let propertyID: UUID?
    var text: String
}

struct LinkRequest: Equatable {
    let pageID: UUID
    let blockID: UUID
    let range: NSRange
}

enum DraggedItem: Equatable {
    case block(UUID)
    case page(UUID)
}

/// Schritte je Seite, damit ⌘Z auch Blockoperationen erfasst.
struct PageHistory {
    enum Change: Equatable {
        case typing(EditorField)
        case step
        /// Nicht rückgängig zu machen, etwa Verschieben im Seitenbaum.
        case untracked
    }

    struct Step {
        let page: Page
        /// Seite, die beim Ändern offen war. Zellen einer Tabelle ändern Einträge, ohne sie zu öffnen.
        let owner: UUID?
        /// Schritte derselben Gruppe gehören über mehrere Seiten zusammen.
        let group: UUID
        let date: Date
    }

    enum Direction { case undo, redo }

    private var undoSteps: [Step] = []
    private var redoSteps: [Step] = []
    private var typing: (field: EditorField, date: Date)?

    var pages: [Page] { (undoSteps + redoSteps).map(\.page) }

    func next(_ direction: Direction) -> Step? { direction == .undo ? undoSteps.last : redoSteps.last }

    mutating func record(_ before: Page, _ change: Change, owner: UUID?, group: UUID = UUID(), at date: Date = Date()) {
        switch change {
        case .untracked:
            return
        case .typing(let field):
            let continues = typing.map { $0.field == field && date.timeIntervalSince($0.date) < 1 } ?? false
            typing = (field, date)
            if continues { return }
        case .step:
            typing = nil
        }
        undoSteps.append(Step(page: before, owner: owner, group: group, date: date))
        if undoSteps.count > 200 { undoSteps.removeFirst() }
        redoSteps = []
    }

    mutating func step(_ direction: Direction, from current: Page, at date: Date) -> Page? {
        guard let step = direction == .undo ? undoSteps.popLast() : redoSteps.popLast() else { return nil }
        let reverse = Step(page: current, owner: step.owner, group: step.group, date: date)
        if direction == .undo { redoSteps.append(reverse) } else { undoSteps.append(reverse) }
        typing = nil
        return step.page
    }

    /// Nach einem Konflikt lebt der Entwurf unter einer neuen ID weiter.
    mutating func reassign(from old: UUID, to new: UUID) {
        func moved(_ steps: [Step]) -> [Step] {
            steps.map { Step(page: $0.page, owner: $0.owner == old ? new : $0.owner, group: $0.group, date: $0.date) }
        }
        (undoSteps, redoSteps) = (moved(undoSteps), moved(redoSteps))
    }
}

struct FocusRequest: Equatable {
    let pageID: UUID
    let field: EditorField
    /// nil setzt den Cursor ans Ende.
    let utf16Offset: Int?
    let serial: Int
    /// false, wenn der Fokus still zurückkehrt, während die Seite gerade rollt.
    var scrolls = true
}

enum SlashOption: Hashable {
    case block(BlockKind)
    case database

    static let all = BlockKind.allCases.map(SlashOption.block) + [.database]
}

struct SlashMenu: Equatable {
    let blockID: UUID
    var options: [SlashOption]
    var selection = 0
}

struct ConflictNote: Equatable {
    let originalID: UUID
    let copyID: UUID
}

enum SaveStatus: Equatable {
    case saved, saving, conflict
    case failed(String)
}

@MainActor @Observable
final class WorkspaceModel {
    enum Phase { case welcome, opening, ready }

    private struct PageState {
        var draft: Page
        var fingerprint: Fingerprint
        /// Zählt Änderungen am Entwurf. Gespeichert ist er nur bei Gleichstand.
        var generation = 0
        var savedGeneration = 0
        var failure: String?
        var history = PageHistory()
        var isDirty: Bool { generation != savedGeneration }

        init(_ loaded: LoadedPage) {
            draft = loaded.page
            fingerprint = loaded.fingerprint
        }
    }

    private(set) var phase = Phase.welcome
    private(set) var workspaceName = ""
    private(set) var tree = PageTree()
    /// Ausdrücklich gelöschte Seiten, zuletzt gelöschte zuerst.
    private(set) var trash: [Page] = []
    private var trashedIDs: Set<UUID> = []
    private(set) var problems: [PageProblem] = []
    private(set) var selectedPageID: UUID?
    private(set) var focusRequest: FocusRequest?
    private(set) var slashMenu: SlashMenu?
    var mentionMenu: MentionMenu?
    /// Ziel zu den Seiten, die darauf verweisen.
    private(set) var linkSources: [UUID: Set<UUID>] = [:]
    private(set) var textSelection: TextSelection?
    var blockSelection: BlockSelection?
    var parkedCaret: ParkedCaret?
    @ObservationIgnored var selectionSerial = 0
    /// Lage der Blockzeilen auf dem Bildschirm, für das Markieren mit der Maus.
    @ObservationIgnored let blockRows = BlockRowRegistry()
    /// Kennung des Ordners. Bilder und Dateien gibt es nur in ihrem eigenen.
    private(set) var workspaceID: UUID?
    var linkRequest: LinkRequest?
    var isSidebarVisible = true
    @ObservationIgnored var dragged: DraggedItem?
    /// Gewählte Ansicht je Datenbank. Bewusst nicht in der Datei, sonst gäbe es beim Umschalten Konflikte.
    var selectedViews: [UUID: UUID] = [:]
    /// Aufgeschlagener Monat je Kalenderansicht. Ohne Eintrag gilt der heutige.
    var calendarMonths: [UUID: CalendarMonth] = [:]
    /// Zelle, in der gerade getippt wird.
    var cellEdit: CellEdit?
    @ObservationIgnored var stepGroup: UUID?
    /// Der Workspace ist gerade nicht lesbar, etwa weil das Volume fehlt.
    private(set) var workspaceWarning: String?
    var expandedPages: Set<UUID> = []
    var errorMessage: String?
    var isSearchPresented = false

    private var pages: [UUID: PageState] = [:] { didSet { cachedIndex = nil } }
    @ObservationIgnored private var cachedIndex: PageIndex?
    /// Zuletzt angelegte Verknüpfung, für die Folio eine Gegenspalte anbietet.
    var reverseOffer: ReverseOffer?
    private var conflicts: [ConflictNote] = []
    private var unresolvedVersions: Set<UUID> = []

    @ObservationIgnored private let saveDelay: Duration
    @ObservationIgnored private(set) var store: (any WorkspaceStore)?
    @ObservationIgnored private var presenter: WorkspacePresenter?
    @ObservationIgnored private var delayedSaves: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var activeSaves: [UUID: Task<UUID, Never>] = [:]
    @ObservationIgnored private var delayedReload: Task<Void, Never>?
    @ObservationIgnored private var isReloading = false
    @ObservationIgnored private var needsReload = false
    /// Steigt mit jedem eigenen Schreibvorgang und entwertet ältere Lesestände.
    @ObservationIgnored private var writeCount = 0
    @ObservationIgnored private var focusSerial = 0

    init(saveDelay: Duration = .milliseconds(500)) {
        self.saveDelay = saveDelay
    }

    // MARK: Workspace

    static var defaultBackupRoot: URL { .applicationSupportDirectory.appending(path: "Folio/Backups") }

    func open(folder url: URL, backupRoot: URL = WorkspaceModel.defaultBackupRoot) async {
        let presenter = WorkspacePresenter(url: url) { [weak self] in
            Task { @MainActor in self?.scheduleReload() }
        }
        let store = FileWorkspaceStore(
            root: url, backupRoot: backupRoot, files: LocalFileAccess(presenter: presenter),
            conflictSuffix: L("Konfliktkopie")
        )
        await open(store: store, name: url.lastPathComponent, presenter: presenter)
    }

    /// Ein Fehlschlag lässt den bisher geöffneten Workspace bestehen.
    func open(store newStore: any WorkspaceStore, name: String, presenter newPresenter: WorkspacePresenter? = nil) async {
        guard phase != .opening else { return }
        guard await flushAll().isEmpty else {
            errorMessage = L("Es gibt ungesicherte Änderungen. Behebe zuerst den Speicherfehler, bevor du den Ordner wechselst.")
            return
        }
        let previousPhase = phase
        phase = .opening
        do {
            let snapshot = try await newStore.open()
            if let presenter { NSFileCoordinator.removeFilePresenter(presenter) }
            if let newPresenter { NSFileCoordinator.addFilePresenter(newPresenter) }
            presenter = newPresenter
            store = newStore
            workspaceName = name
            pages = [:]
            conflicts = []
            expandedPages = []
            clearSelection()
            storagePhase = nil
            workspaceWarning = nil
            workspaceID = snapshot.workspaceID
            apply(snapshot)
            phase = .ready
        } catch {
            phase = previousPhase
            errorMessage = describe(error)
        }
    }

    func scheduleReload() {
        delayedReload?.cancel()
        delayedReload = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { await reload() }
        }
    }

    func reload() async {
        guard phase == .ready, let store else { return }
        guard !isReloading else { needsReload = true; return }
        isReloading = true
        defer { isReloading = false }
        repeat {
            needsReload = false
            let before = writeCount
            do {
                let snapshot = try await store.load()
                if writeCount != before || !activeSaves.isEmpty {
                    // Der Lesestand kann älter sein als eine eigene Speicherung.
                    for save in activeSaves.values { _ = await save.value }
                    needsReload = true
                } else {
                    apply(snapshot)
                    workspaceWarning = nil
                }
            } catch {
                workspaceWarning = describe(error)
            }
        } while needsReload
    }

    private func apply(_ snapshot: WorkspaceSnapshot) {
        let loaded = Dictionary(uniqueKeysWithValues: snapshot.pages.map { ($0.page.id, $0) })
        for (id, page) in loaded {
            if let state = pages[id], state.isDirty || state.fingerprint == page.fingerprint { continue }
            pages[id] = PageState(page)
        }
        for (id, state) in pages where loaded[id] == nil && !state.isDirty {
            pages[id] = nil
            if selectedPageID == id { clearSelection() }
        }
        problems = snapshot.problems
        unresolvedVersions = snapshot.unresolvedConflicts
        rebuildTree()
        if let selectedPageID { refreshLinks(of: selectedPageID) }
    }

    func requestDownload(_ problem: PageProblem) async {
        do {
            try await store?.requestDownload(fileName: problem.fileName)
        } catch {
            errorMessage = describe(error)
        }
    }

    // MARK: Seiten

    func page(_ id: UUID) -> Page? { pages[id]?.draft }

    func search(_ query: String) -> [SearchHit] { PageSearch.hits(for: query, in: pages.values.map(\.draft)) }

    func select(_ id: UUID?) {
        guard id != selectedPageID else { return }
        commitCell()
        if let previous = selectedPageID { Task { await flush(previous) } }
        guard let id, pages[id] != nil else { clearSelection(); return }
        clearSelection()
        selectedPageID = id
        refreshLinks(of: id)
        // Mit Abbruch, falls Seiten einen Zyklus bilden.
        var visited: Set = [id]
        var parent = pages[id]?.draft.parentID
        while let current = parent, visited.insert(current).inserted {
            expandedPages.insert(current)
            parent = pages[current]?.draft.parentID
        }
    }

    private func clearSelection() {
        selectedPageID = nil
        focusRequest = nil
        slashMenu = nil
        mentionMenu = nil
        textSelection = nil
        blockSelection = nil
        parkedCaret = nil
        linkRequest = nil
        reverseOffer = nil
    }

    func createPage(parentID: UUID? = nil) async {
        guard let id = await addPage(parentID: parentID) else { return }
        select(id)
        focus(.title, of: id)
    }

    func addPage(parentID: UUID?, configure: (inout Page) -> Void = { _ in }) async -> UUID? {
        guard phase == .ready, let store else { return nil }
        do {
            var page = Page(parentID: parentID)
            page.position = PageTree.move(page.id, .lastChild(of: parentID), in: drafts)?.positions[page.id] ?? 0
            configure(&page)
            let loaded = try await store.create(page)
            writeCount += 1
            pages[page.id] = PageState(loaded)
            rebuildTree()
            return page.id
        } catch {
            errorMessage = describe(error)
            return nil
        }
    }

    var drafts: [Page] { pages.values.map(\.draft) }
    /// Entwürfe und alle Stände, die Widerrufen und Wiederholen zurückholen können.
    var pagesInMemory: [Page] { pages.values.flatMap { [$0.draft] + $0.history.pages } }

    /// Grundlage für Verknüpfungen und Auswertungen, bis zur nächsten Änderung zwischengespeichert.
    var pageIndex: PageIndex {
        let all = drafts
        if let cachedIndex { return cachedIndex }
        let index = PageIndex(all, untitled: L("Ohne Titel"))
        cachedIndex = index
        return index
    }

    /// Setzt aktuelle Titel in die Verweise ein. Gilt nicht als Änderung, geschrieben wird erst mit der nächsten Bearbeitung.
    private func refreshLinks(of id: UUID) {
        guard let old = pages[id]?.draft else { return }
        var draft = old
        for index in draft.blocks.indices { draft.blocks[index].refreshPageLinks(linkText) }
        if draft != old { pages[id]?.draft = draft }
    }

    private func rebuildTree() {
        let all = drafts
        linkSources = Backlinks.index(all)
        tree = PageTree(pages: all)
        trashedIDs = PageTree.trashedIDs(in: all)
        trash = all.filter { $0.trashedAt != nil }.sorted { ($0.trashedAt!, $0.id.uuidString) > ($1.trashedAt!, $1.id.uuidString) }
    }

    /// Von der obersten Seite bis zur Elternseite.
    func ancestors(of id: UUID) -> [Page] {
        var result: [Page] = []
        var visited: Set = [id]
        var parent = page(id)?.parentID
        while let current = parent, visited.insert(current).inserted, let page = page(current) {
            result.insert(page, at: 0)
            parent = page.parentID
        }
        return result
    }

    func setIcon(_ icon: String?, of id: UUID) { mutate(id) { $0.icon = icon } }
    func setCover(_ cover: PageCover?, of id: UUID) { mutate(id) { $0.cover = cover } }
    func toggleFavorite(_ id: UUID) { mutate(id, .untracked) { $0.isFavorite.toggle() } }

    @discardableResult
    func movePage(_ id: UUID, _ placement: PageTree.Placement) -> Bool {
        guard pages[id] != nil, let move = PageTree.move(id, placement, in: drafts) else { return false }
        for (pageID, position) in move.positions {
            mutate(pageID, .untracked) {
                $0.position = position
                if pageID == id { $0.parentID = move.parentID }
            }
        }
        if let parent = move.parentID { expandedPages.insert(parent) }
        return true
    }

    /// Tauscht die Seite mit der vorherigen oder nächsten auf derselben Ebene.
    func movePage(_ id: UUID, by step: Int) {
        guard let page = page(id) else { return }
        let siblings = drafts.filter { $0.parentID == page.parentID && !trashedIDs.contains($0.id) }.sorted(by: PageTree.precedes)
        guard let index = siblings.firstIndex(where: { $0.id == id }), siblings.indices.contains(index + step) else { return }
        let target = siblings[index + step].id
        movePage(id, step < 0 ? .before(target) : .after(target))
    }

    // MARK: Import

    /// Laufender Import. nil blendet den Dialog aus.
    var importPhase: ImportPhase?
    /// Gesetzt, solange der Dialog zum Aufräumen offen ist.
    var storagePhase: StoragePhase?
    /// Dateien, die gerade in den Workspace kopiert werden.
    var filesBeingAdded = 0
    /// Schreibgeschützte Kopie, die die Vorschau gerade zeigt.
    var previewURL: URL?
    @ObservationIgnored let previewFolder = FileManager.default.temporaryDirectory.appending(path: "FolioPreview-\(UUID().uuidString)", directoryHint: .isDirectory)
    @ObservationIgnored var importTask: Task<Void, Never>?

    /// Legt fertige Seiten samt Bildern und Dateien an. Bereits Angelegtes bleibt bei Abbruch oder Fehler stehen.
    func writeImport(_ plan: ImportPlan, root: Page, progress: (Int) -> Void) async -> (count: Int, failure: ImportFailure?) {
        guard let store else { return (0, .error(L("Es ist kein Workspace geöffnet."))) }
        var written: [LoadedPage] = []
        var names: [String: String] = [:]
        var failure: ImportFailure?
        // Alle Seiten auf einmal übernehmen, sonst entstünde der Seitenbaum für jede Seite neu.
        defer {
            for loaded in written { pages[loaded.page.id] = PageState(loaded) }
            rebuildTree()
        }
        do {
            var top = root
            top.position = PageTree.move(root.id, .lastChild(of: nil), in: drafts + [root])?.positions[root.id] ?? 0
            written.append(try await store.create(top))
            writeCount += 1
            for var page in plan.pages {
                if Task.isCancelled {
                    failure = .cancelled
                    break
                }
                for index in page.blocks.indices {
                    guard let placeholder = page.blocks[index].asset, let url = plan.assets[placeholder] else { continue }
                    if names[placeholder] == nil {
                        names[placeholder] = try await store.addAsset(copying: url)
                    }
                    page.blocks[index].asset = names[placeholder]
                }
                written.append(try await store.create(page))
                writeCount += 1
                progress(written.count - 1)
            }
        } catch {
            failure = .error(describe(error))
        }
        return (max(written.count - 1, 0), failure)
    }

    // MARK: Papierkorb

    func isInTrash(_ id: UUID) -> Bool { trashedIDs.contains(id) }

    func moveToTrash(_ id: UUID) {
        // Ganze Sekunden, weil die Datei keine Bruchteile speichert.
        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        mutate(id, .untracked) { $0.trashedAt = now }
    }

    func restore(_ id: UUID) {
        guard let parent = page(id)?.parentID else { return mutate(id, .untracked) { $0.trashedAt = nil } }
        let parentIsGone = pages[parent] == nil || trashedIDs.contains(parent)
        mutate(id, .untracked) {
            $0.trashedAt = nil
            if parentIsGone { $0.parentID = nil }
        }
    }

    func subpageCount(of id: UUID) -> Int { PageTree.subtreeIDs(of: id, in: drafts).count - 1 }

    /// Löscht die Seite samt Unterseiten. Der Store legt vorher von jeder Datei eine lokale Sicherung an.
    func deletePermanently(_ id: UUID) async {
        guard let store, isInTrash(id) else { return }
        // Die Seite selbst zuletzt: Nach einem Fehler bleibt der Rest im Papierkorb auffindbar.
        let ids = PageTree.subtreeIDs(of: id, in: drafts).subtracting([id]) + [id]
        do {
            for pageID in ids {
                let knownConflicts = conflicts.count
                guard await flush(pageID) else { throw WorkspaceError.changedExternally }
                guard conflicts.count == knownConflicts, let state = pages[pageID], !state.isDirty else {
                    throw WorkspaceError.changedExternally
                }
                try await store.delete(pageID, basedOn: state.fingerprint)
                writeCount += 1
                delayedSaves.removeValue(forKey: pageID)?.cancel()
                pages[pageID] = nil
                if selectedPageID == pageID { clearSelection() }
            }
        } catch {
            errorMessage = describe(error)
        }
        rebuildTree()
    }

    // MARK: Bilder

    func imageData(_ name: String) async throws -> Data {
        guard let store else { throw WorkspaceError.notOpened }
        return try await store.assetData(name)
    }

    private func storeImage(_ data: Data, fileExtension: String) async -> String? {
        guard let store else { return nil }
        do {
            return try await store.addAsset(data, fileExtension: fileExtension)
        } catch {
            errorMessage = describe(error)
            return nil
        }
    }

    func setImage(_ data: Data, fileExtension: String, block blockID: UUID, of id: UUID) async {
        guard let name = await storeImage(data, fileExtension: fileExtension) else { return }
        change(blockID, of: id) { $0.asset = name }
    }

    func insertImage(_ data: Data, fileExtension: String, after blockID: UUID, of id: UUID) async {
        guard let name = await storeImage(data, fileExtension: fileExtension) else { return }
        var block = Block(kind: .image)
        block.asset = name
        mutate(id) { $0.insert(block, after: blockID) }
    }

    func setCoverImage(_ data: Data, fileExtension: String, of id: UUID) async {
        guard let name = await storeImage(data, fileExtension: fileExtension) else { return }
        setCover(PageCover(asset: name), of: id)
    }

    // MARK: Bearbeiten

    func updateTitle(_ title: String, of id: UUID) {
        mutate(id, .typing(.title)) { $0.title = title.replacingOccurrences(of: "\n", with: " ") }
    }

    private func block(_ blockID: UUID, of id: UUID) -> Block? { page(id)?.textBlock(blockID) }

    private func change(_ blockID: UUID, of id: UUID, _ kind: PageHistory.Change = .step, _ body: (inout Block) -> Void) {
        mutate(id, kind) { $0.changeTextBlock(blockID, body) }
    }

    func updateContent(_ content: RichText, block blockID: UUID, of pageID: UUID, isComposing: Bool = false, caret: TextCaret? = nil) {
        let id = target(for: pageID)
        guard let old = block(blockID, of: id) else { return }
        change(blockID, of: id, .typing(.block(blockID))) { $0.content = content }
        let text = content.text
        // In Zellen gibt es keine Blocktypen, also weder Kürzel noch Blockauswahl.
        if page(id)?.index(of: blockID) == nil {
            // Nur Verweise
        } else if !isComposing, applyShortcut(from: old, to: content, of: id) {
            closeSlashMenu(for: blockID)
        } else if old.text.isEmpty, text == "/", old.kind != .code, !isComposing {
            slashMenu = SlashMenu(blockID: blockID, options: SlashOption.all)
        } else if slashMenu?.blockID == blockID, old.text != text {
            let options = text.hasPrefix("/") ? Self.slashOptions(for: String(text.dropFirst())) : []
            slashMenu = options.isEmpty ? nil : SlashMenu(blockID: blockID, options: options)
        }
        if !isComposing, let caret, old.text != text, let new = block(blockID, of: id) {
            updateMentionMenu(in: new, old: old.content, caret: caret, of: id)
        }
    }

    private static func slashOptions(for query: String) -> [SlashOption] {
        SlashOption.all.filter { kind in
            query.isEmpty || ([kind.label] + kind.keywords).contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    /// Wandelt Kürzel wie "# " beim Tippen um. Ein eigener Schritt, damit ⌘Z das Getippte zurückholt.
    private func applyShortcut(from old: Block, to content: RichText, of id: UUID) -> Bool {
        guard old.kind == .paragraph || old.kind == .bulleted, content.length == old.content.length + 1 else { return false }
        let text = content.text
        var match: (kind: BlockKind, length: Int, checked: Bool)?
        if let found = MarkdownParser.shortcut(in: text), MarkdownParser.shortcut(in: old.text) == nil { match = found }
        for (prefix, kind) in [("> ", BlockKind.toggle), ("\" ", .quote), ("“ ", .quote), ("„ ", .quote)]
        where text.hasPrefix(prefix) && !old.text.hasPrefix(prefix) { match = (kind, 2, false) }
        if text == "---" { match = (.divider, 3, false) }
        if text == "```" { match = (.code, 3, false) }
        guard let match, old.kind == .paragraph || match.kind == .task else { return false }
        convert(old.id, to: match.kind, of: id) {
            $0.content = content.slice(match.length..<content.length)
            if match.kind == .task { $0.checked = match.checked }
        }
        return true
    }

    /// Setzt den Blocktyp und den Cursor. Hinter einer Trennlinie geht es in einem neuen Absatz weiter.
    private func convert(_ blockID: UUID, to kind: BlockKind, of id: UUID, _ body: (inout Block) -> Void) {
        let next = Block()
        mutate(id) { page in
            guard let index = page.index(of: blockID) else { return }
            body(&page.blocks[index])
            page.blocks[index].setKind(kind)
            if kind == .task, page.blocks[index].checked == nil { page.blocks[index].checked = false }
            if kind == .divider {
                page.blocks[index].text = ""
                page.insert(next, after: blockID)
            }
        }
        let cell = kind == .table ? page(id)?.textBlock(blockID)?.table?.cells.first?.id : nil
        focus(.block(kind == .divider ? next.id : cell ?? blockID), of: id, at: 0)
    }

    func setKind(_ kind: BlockKind, block blockID: UUID, of id: UUID) {
        change(blockID, of: id) { $0.setKind(kind) }
    }

    func toggleTask(_ blockID: UUID, of id: UUID) {
        change(blockID, of: id) { if $0.kind == .task { $0.checked = $0.checked != true } }
    }

    func toggleCollapsed(_ blockID: UUID, of id: UUID) {
        change(blockID, of: id, .untracked) { if $0.kind == .toggle { $0.isCollapsed.toggle() } }
    }

    func setColor(_ color: BlockColor?, block blockID: UUID, of id: UUID) { change(blockID, of: id) { $0.color = color } }
    func setBackground(_ color: BlockColor?, block blockID: UUID, of id: UUID) { change(blockID, of: id) { $0.background = color } }
    func setLanguage(_ language: CodeLanguage?, block blockID: UUID, of id: UUID) {
        change(blockID, of: id) { if $0.kind == .code { $0.language = language?.rawValue } }
    }
    func setBlockIcon(_ icon: String?, block blockID: UUID, of id: UUID) { change(blockID, of: id) { $0.icon = icon } }

    func duplicateBlock(_ blockID: UUID, of id: UUID) {
        var copy: UUID?
        mutate(id) { copy = $0.duplicateBlock(blockID) }
        if let copy { focus(.block(copy), of: id) }
    }

    func removeBlock(_ blockID: UUID, of id: UUID) { mutate(id) { $0.removeBlock(blockID) } }

    func moveBlock(_ blockID: UUID, by step: Int, of id: UUID) {
        mutate(id) { $0.moveBlock(blockID, by: step) }
        focus(.block(blockID), of: id)
    }

    @discardableResult
    func moveBlock(_ blockID: UUID, _ edge: Page.DropEdge, _ targetID: UUID, of id: UUID) -> Bool {
        var moved = false
        mutate(id) { moved = $0.moveBlock(blockID, edge, targetID) }
        return moved
    }

    /// Plus neben einem Block: leeren Absatz bereitstellen und die Blockauswahl öffnen.
    func addBlock(after blockID: UUID, of id: UUID) {
        guard let current = block(blockID, of: id) else { return }
        var target = blockID
        if current.kind != .paragraph || !current.text.isEmpty {
            let new = Block()
            mutate(id) { $0.insert(new, after: blockID) }
            target = new.id
        }
        slashMenu = SlashMenu(blockID: target, options: SlashOption.all)
        focus(.block(target), of: id, at: 0)
    }

    func paste(_ blocks: [Block], into blockID: UUID, atUTF16 offset: Int, of pageID: UUID) {
        let id = target(for: pageID)
        var caret: BlockCaret?
        mutate(id) { caret = $0.paste(blocks, into: blockID, atUTF16: offset) }
        if let caret { focus(.block(caret.blockID), of: id, at: caret.utf16Offset) }
    }

    func chooseSlashOption(_ option: SlashOption, of id: UUID) {
        guard let menu = slashMenu else { return }
        slashMenu = nil
        switch option {
        case .database: Task { await createSubpage(in: menu.blockID, of: id, database: Self.starterDatabase()) }
        case .block(.page): Task { await createSubpage(in: menu.blockID, of: id) }
        case .block(let kind): convert(menu.blockID, to: kind, of: id) { $0.text = "" }
        }
    }

    /// Legt eine Unterseite an und verlinkt sie an der Stelle des Blocks.
    func createSubpage(in blockID: UUID, of id: UUID, database: Database? = nil) async {
        guard let child = await addPage(parentID: id, configure: { $0.database = database }) else { return }
        change(blockID, of: id) {
            $0.text = ""
            $0.setKind(.page)
            $0.pageID = child
        }
        select(child)
        focus(.title, of: child)
    }

    func closeSlashMenu(for blockID: UUID) {
        if slashMenu?.blockID == blockID { slashMenu = nil }
    }

    func closeMenus(for blockID: UUID) {
        closeSlashMenu(for: blockID)
        if mentionMenu?.blockID == blockID { mentionMenu = nil }
    }

    // MARK: Formatierung

    func selectionChanged(_ selection: TextSelection?, in blockID: UUID) {
        // Die Meldung eines verlassenen Blocks darf die neue Markierung nicht aufheben.
        if selection == nil, textSelection?.blockID != blockID { return }
        if selection != textSelection { textSelection = selection }
    }

    func toggleStyle(_ style: TextStyle, value: String? = nil, in range: NSRange, block blockID: UUID, of id: UUID) {
        guard range.length > 0 else { return }
        change(blockID, of: id) {
            if $0.kind != .code { $0.content = $0.content.toggling(style, value: value, in: range.lowerBound..<range.upperBound) }
        }
    }

    /// nil entfernt den Stil.
    func setStyle(_ style: TextStyle, value: String?, in range: NSRange, block blockID: UUID, of id: UUID) {
        guard range.length > 0 else { return }
        let bounds = range.lowerBound..<range.upperBound
        change(blockID, of: id) {
            guard $0.kind != .code else { return }
            $0.content = value == nil ? $0.content.removing(style, in: bounds) : $0.content.setting(style, value: value, in: bounds)
        }
    }

    func requestLink() {
        guard let selection = textSelection, block(selection.blockID, of: selection.pageID)?.kind != .code else { return }
        linkRequest = LinkRequest(pageID: selection.pageID, blockID: selection.blockID, range: selection.range)
    }

    func currentLink(for request: LinkRequest) -> String? {
        block(request.blockID, of: request.pageID)?.content.marks
            .first { $0.style == .link && $0.linkedPageID == nil && $0.start < request.range.upperBound && $0.end > request.range.lowerBound }?.value
    }

    func finishLink(_ request: LinkRequest, address: String) {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            setStyle(.link, value: nil, in: request.range, block: request.blockID, of: request.pageID)
        } else if let link = LinkAddress.normalized(trimmed) {
            setStyle(.link, value: link, in: request.range, block: request.blockID, of: request.pageID)
        } else {
            errorMessage = L("Diese Adresse ist kein gültiger Web- oder Mail-Link.")
        }
        focus(.block(request.blockID), of: request.pageID, at: request.range.upperBound)
    }

    // MARK: Rückgängig

    func undo() { stepHistory(.undo) }
    func redo() { stepHistory(.redo) }

    /// Nimmt den jüngsten Schritt, der auf der offenen Seite entstand. Dazu zählen Zellen und Verknüpfungen anderer Seiten.
    private func stepHistory(_ direction: PageHistory.Direction) {
        guard let selected = selectedPageID, let page = page(selected) else { return }
        let steps = pages.keys.compactMap { id in
            pages[id]?.history.next(direction).flatMap { $0.owner == selected ? (id: id, step: $0) : nil }
        }
        guard let newest = steps.max(by: { $0.step.date < $1.step.date }) else { return }
        slashMenu = nil
        mentionMenu = nil
        let now = Date()
        for (id, _) in steps.filter({ $0.step.group == newest.step.group }) {
            guard let current = pages[id]?.draft, let target = pages[id]?.history.step(direction, from: current, at: now) else { continue }
            mutate(id, .untracked) {
                $0.title = target.title
                $0.icon = target.icon
                $0.cover = target.cover
                $0.blocks = target.blocks
                $0.database = target.database
                $0.values = target.values
            }
            // Ältere Stände tragen noch frühere Titel.
            if id == selected { refreshLinks(of: id) }
            if id == selected, page.database == nil { focusChange(from: current, to: target) }
        }
    }

    private func focusChange(from current: Page, to target: Page) {
        let id = current.id
        if current.title != target.title { return focus(.title, of: id) }
        let known = Dictionary(uniqueKeysWithValues: current.blocks.map { ($0.id, $0) })
        guard let changed = target.visibleBlocks.first(where: { known[$0.id] != $0 && (Self.isEditable($0) || $0.table != nil) }) else { return }
        if let table = changed.table {
            let old = known[changed.id]?.table
            if let cell = table.cells.first(where: { old?[$0.id] != $0.content }) { focus(.block(cell.id), of: id) }
            return
        }
        // Cursor hinter die geänderte Stelle.
        let new = Array(changed.text.utf16), old = Array((known[changed.id]?.text ?? "").utf16)
        let suffix = zip(new.reversed(), old.reversed()).prefix { $0 == $1 }.count
        focus(.block(changed.id), of: id, at: new.count - suffix)
    }

    // MARK: Tastatur

    static func isEditable(_ block: Block) -> Bool { block.kind.hasText && (block.kind != .image || block.asset != nil) }

    /// Erstes Textfeld nach unten, bei einer Tabelle ihre erste Zelle.
    static func firstField(in blocks: some Sequence<Block>) -> EditorField? {
        blocks.lazy.compactMap { block in block.table.map { .block($0.rows[0][0].id) } ?? (isEditable(block) ? .block(block.id) : nil) }.first
    }

    /// Nächstes Textfeld nach oben, bei einer Tabelle die erste Zelle der letzten Zeile.
    static func lastField(in blocks: some Collection<Block>) -> EditorField? {
        Array(blocks).reversed().lazy
            .compactMap { block in block.table.map { .block($0.rows[$0.rows.count - 1][0].id) } ?? (isEditable(block) ? .block(block.id) : nil) }.first
    }

    /// Klick unter den Text: am Ende in einem leeren Absatz weiterschreiben.
    func focusEnd(of id: UUID) {
        guard let page = page(id) else { return }
        if let last = page.visibleBlocks.last, last.kind == .paragraph, last.text.isEmpty {
            return focus(.block(last.id), of: id)
        }
        let new = Block()
        mutate(id) { $0.blocks.append(new) }
        focus(.block(new.id), of: id)
    }

    /// Liefert false, wenn das Textfeld die Taste selbst verarbeiten soll.
    func handle(_ command: EditorCommand, in field: EditorField, of pageID: UUID) -> Bool {
        let id = target(for: pageID)
        guard let page = page(id) else { return false }
        if case .block(let blockID) = field, let menu = slashMenu, menu.blockID == blockID {
            switch command {
            case .moveUp: slashMenu?.selection = (menu.selection + menu.options.count - 1) % menu.options.count
            case .moveDown: slashMenu?.selection = (menu.selection + 1) % menu.options.count
            case .insertNewline: chooseSlashOption(menu.options[menu.selection], of: id)
            case .cancel: slashMenu = nil
            default: return false
            }
            return true
        }
        if case .block(let blockID) = field, let menu = mentionMenu, menu.blockID == blockID, !menu.options.isEmpty {
            switch command {
            case .moveUp: mentionMenu?.selection = (menu.selection + menu.options.count - 1) % menu.options.count
            case .moveDown: mentionMenu?.selection = (menu.selection + 1) % menu.options.count
            case .insertNewline, .indent: Task { await chooseMention(menu.options[menu.selection], of: id) }
            case .cancel: mentionMenu = nil
            default: return false
            }
            return true
        }
        switch field {
        case .title: return handleInTitle(command, page: page)
        case .block(let blockID): return handle(command, block: blockID, page: page)
        case .database: return false
        }
    }

    private func handleInTitle(_ command: EditorCommand, page: Page) -> Bool {
        if page.database != nil { 
            // Unter dem Titel folgt kein Text. Return soll trotzdem keinen Umbruch einfügen.
            if case .insertNewline = command { return true }
            return false
        }
        switch command {
        case .insertNewline:
            if let first = page.blocks.first, Self.isEditable(first) {
                focus(.block(first.id), of: page.id, at: 0)
            } else {
                let new = Block()
                mutate(page.id) { $0.blocks.insert(new, at: 0) }
                focus(.block(new.id), of: page.id)
            }
        case .moveDown(atEdge: true), .indent:
            guard let first = Self.firstField(in: page.visibleBlocks) else { return false }
            focus(first, of: page.id, at: 0)
        default:
            return false
        }
        return true
    }

    private func handle(_ command: EditorCommand, block blockID: UUID, page: Page) -> Bool {
        if startBlockSelection(command, at: blockID, of: page) { return true }
        if let table = page.tableBlock(containing: blockID) { return handle(command, cell: blockID, in: table, page: page) }
        let id = page.id
        switch command {
        case .insertNewline(let offset):
            var caret: BlockCaret?
            mutate(id) { caret = $0.splitBlock(blockID, atUTF16: offset) }
            if let caret { focus(.block(caret.blockID), of: id, at: caret.utf16Offset) }
        case .deleteBackwardAtStart:
            var caret: BlockCaret?
            mutate(id) { caret = $0.deleteBackwardAtStart(of: blockID) }
            guard let caret else { return false }
            focus(.block(caret.blockID), of: id, at: caret.utf16Offset)
        case .moveUp(atEdge: true):
            let visible = page.visibleBlocks
            guard let index = visible.firstIndex(where: { $0.id == blockID }) else { return false }
            focus(Self.lastField(in: visible[..<index]) ?? .title, of: id)
        case .moveDown(atEdge: true):
            let visible = page.visibleBlocks
            guard let index = visible.firstIndex(where: { $0.id == blockID }),
                  let next = Self.firstField(in: visible[(index + 1)...]) else { return false }
            focus(next, of: id, at: 0)
        case .indent:
            mutate(id) { $0.indent(blockID) }
        case .outdent: mutate(id) { $0.outdent(blockID) }
        case .moveBlock(let step): moveBlock(blockID, by: step, of: id)
        case .duplicate: duplicateBlock(blockID, of: id)
        case .toggleChecked:
            guard page.blocks.contains(where: { $0.id == blockID && $0.kind == .task }) else { return false }
            toggleTask(blockID, of: id)
        case .toggleStyle(let style, let range): toggleStyle(style, in: range, block: blockID, of: id)
        case .setLink(let address, let range): setStyle(.link, value: address, in: range, block: blockID, of: id)
        case .moveUp, .moveDown, .cancel, .extendSelection, .selectAllBlocks: return false
        }
        return true
    }

    func focus(_ field: EditorField, of id: UUID, at offset: Int? = nil, scrolls: Bool = true) {
        focusSerial += 1
        focusRequest = FocusRequest(pageID: id, field: field, utf16Offset: offset, serial: focusSerial, scrolls: scrolls)
    }

    func focusTitle(of id: UUID) { focus(.title, of: id) }
    func focusBlock(_ blockID: UUID, of id: UUID, at offset: Int) { focus(.block(blockID), of: id, at: offset) }

    func focusApplied(_ serial: Int) {
        if focusRequest?.serial == serial { focusRequest = nil }
    }

    /// Nach einem Konflikt kann eine Eingabe noch die ID des Originals tragen.
    func target(for id: UUID) -> UUID {
        guard id != selectedPageID, let selectedPageID,
              conflicts.contains(where: { $0.originalID == id && $0.copyID == selectedPageID })
        else { return id }
        return selectedPageID
    }

    func mutate(_ pageID: UUID, _ kind: PageHistory.Change = .step, _ change: (inout Page) -> Void) {
        let id = target(for: pageID)
        guard var state = pages[id] else { return }
        let before = state.draft
        change(&state.draft)
        guard state.draft != before else { return }
        state.history.record(before, kind, owner: selectedPageID, group: stepGroup ?? UUID())
        state.generation += 1
        pages[id] = state
        let after = state.draft
        if after.title != before.title || after.icon != before.icon || after.isFavorite != before.isFavorite
            || after.position != before.position || after.parentID != before.parentID || after.trashedAt != before.trashedAt {
            rebuildTree()
        } else if after.linkTargets != before.linkTargets {
            linkSources = Backlinks.index(drafts)
        }
        scheduleSave(id)
    }

    // MARK: Speichern

    func status(of id: UUID) -> SaveStatus {
        guard let state = pages[id] else { return .saved }
        if let failure = state.failure { return .failed(failure) }
        if state.isDirty { return .saving }
        return conflict(for: id) != nil || hasUnresolvedVersions(id) ? .conflict : .saved
    }

    func conflict(for id: UUID) -> ConflictNote? { conflicts.last { $0.copyID == id || $0.originalID == id } }
    func dismissConflict(_ note: ConflictNote) { conflicts.removeAll { $0 == note } }
    func hasUnresolvedVersions(_ id: UUID) -> Bool { unresolvedVersions.contains(id) }
    var hasUnsavedChanges: Bool { cellEdit != nil || !activeSaves.isEmpty || pages.values.contains(where: \.isDirty) }

    private func scheduleSave(_ id: UUID) {
        delayedSaves[id]?.cancel()
        delayedSaves[id] = Task {
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled else { return }
            delayedSaves[id] = nil
            await flush(id)
        }
    }

    /// Speichert, bis der neueste Entwurf auf der Platte liegt oder ein Versuch scheitert.
    @discardableResult
    func flush(_ pageID: UUID) async -> Bool {
        var id = pageID
        while pages[id]?.isDirty == true || activeSaves[id] != nil {
            delayedSaves.removeValue(forKey: id)?.cancel()
            id = await saveOnce(id)
            if pages[id]?.failure != nil { return false }
        }
        return true
    }

    /// Liefert die Seiten, die sich nicht speichern ließen.
    func flushAll() async -> [UUID] {
        commitCell()
        for id in Set(pages.filter(\.value.isDirty).keys).union(activeSaves.keys) { await flush(id) }
        return pages.filter(\.value.isDirty).map(\.key)
    }

    /// Genau ein Speichervorgang. Läuft für die Seite schon einer, wird auf ihn gewartet.
    /// Liefert die ID, unter der der Entwurf danach liegt.
    @discardableResult
    func saveOnce(_ id: UUID) async -> UUID {
        if let active = activeSaves[id] { return await active.value }
        let task = Task {
            let result = await performSave(id)
            activeSaves[id] = nil
            return result
        }
        activeSaves[id] = task
        return await task.value
    }

    private func performSave(_ id: UUID) async -> UUID {
        guard let store, let sent = pages[id], sent.isDirty else { return id }
        do {
            let outcome = try await store.save(sent.draft, basedOn: sent.fingerprint)
            writeCount += 1
            guard var state = pages[id] else { return id }
            state.savedGeneration = sent.generation
            state.failure = nil
            switch outcome {
            case .saved(let loaded):
                state.draft.revision = loaded.page.revision
                state.fingerprint = loaded.fingerprint
                pages[id] = state
                return id
            case .conflict(let copy, let current):
                moveDraft(state, from: id, sentTitle: sent.draft.title, to: copy, current: current)
                return copy.page.id
            }
        } catch {
            pages[id]?.failure = describe(error)
            return id
        }
    }

    private func moveDraft(
        _ state: PageState, from id: UUID, sentTitle: String, to copy: LoadedPage, current: LoadedPage?
    ) {
        let copyID = copy.page.id
        var moved = state
        moved.fingerprint = copy.fingerprint
        moved.draft.id = copyID
        moved.history.reassign(from: id, to: copyID)
        moved.draft.revision = copy.page.revision
        moved.draft.title = state.draft.title == sentTitle
            ? copy.page.title
            : Page.conflictTitle(for: state.draft.title, suffix: L("Konfliktkopie"))
        pages[copyID] = moved
        pages[id] = current.map(PageState.init)
        conflicts.append(ConflictNote(originalID: id, copyID: copyID))
        if selectedPageID == id { selectedPageID = copyID }
        if blockSelection?.pageID == id { blockSelection?.pageID = copyID }
        if let request = focusRequest, request.pageID == id {
            focus(request.field, of: copyID, at: request.utf16Offset)
        }
        delayedSaves.removeValue(forKey: id)?.cancel()
        if moved.isDirty { scheduleSave(copyID) }
        rebuildTree()
        // Ein unlesbares Original erscheint erst durch erneutes Einlesen unter den Problemdateien.
        if current == nil { scheduleReload() }
    }

    func writeRescueCopy(of id: UUID) async -> URL? {
        guard let store, let page = page(id) else { return nil }
        do {
            return try await store.writeRescueCopy(of: page)
        } catch {
            errorMessage = describe(error)
            return nil
        }
    }
}
