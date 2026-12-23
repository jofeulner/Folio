import FolioCore
import Foundation
import Observation

enum EditorField: Hashable {
    case title
    case block(UUID)
    /// Structure of a database, such as property names and filters.
    case database
}

/// Keyboard commands that reach beyond the individual text block.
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
    /// Switch from the text to whole blocks, with the neighbor above (-1) or below (1).
    case extendSelection(by: Int)
    case selectAllBlocks
}

/// Selected text the format bar belongs to.
struct TextSelection: Equatable {
    let pageID: UUID
    let blockID: UUID
    let range: NSRange
    /// Position in the text view of the block.
    let rect: CGRect
}

/// Selected blocks, everything between two ends including children.
struct BlockSelection: Equatable {
    var pageID: UUID
    var anchor: UUID
    var head: UUID
    /// Distinguishes a new selection from a changed one.
    let serial: Int
}

struct CellEdit: Equatable {
    var pageID: UUID
    /// nil stands for the title.
    let propertyID: UUID?
    var text: String
    /// Text when editing began. Only a difference counts as a change.
    var original: String
    /// The page changed outside while text was being typed. It is read again once editing ends.
    var missedChange = false
    /// Name of the column when editing began, in case it disappears.
    var propertyName = ""
    var kind: PropertyKind?
    var isChanged: Bool { text != original }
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

/// Steps per page, so that undo also covers block operations.
struct PageHistory {
    enum Change: Equatable {
        case typing(EditorField)
        case step
        /// Cannot be undone, such as moving in the page tree.
        case untracked
    }

    struct Step {
        let page: Page
        /// Page that was open during the change. Cells of a table change entries without opening them.
        let owner: UUID?
        /// Steps of the same group belong together across several pages.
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

    /// After a conflict the draft lives on under a new ID.
    /// Earlier states carry its suffix too, so that undoing does not make it look like the original.
    mutating func reassign(from old: UUID, to new: UUID, suffix: String) {
        func moved(_ steps: [Step]) -> [Step] {
            steps.map { step in
                var page = step.page
                page.title = Page.conflictTitle(for: page.title, suffix: suffix)
                return Step(page: page, owner: step.owner == old ? new : step.owner, group: step.group, date: step.date)
            }
        }
        (undoSteps, redoSteps) = (moved(undoSteps), moved(redoSteps))
    }
}

struct FocusRequest: Equatable {
    let pageID: UUID
    let field: EditorField
    /// nil puts the caret at the end.
    let utf16Offset: Int?
    let serial: Int
    /// false when focus returns silently while the page is being scrolled.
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
        /// Counts changes to the draft. It is only saved when both are equal.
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
    /// Explicitly deleted pages, most recently deleted first.
    private(set) var trash: [Page] = []
    private var trashedIDs: Set<UUID> = []
    /// Templates and their subpages.
    private(set) var templateIDs: Set<UUID> = []
    private(set) var problems: [PageProblem] = []
    private(set) var selectedPageID: UUID?
    private(set) var focusRequest: FocusRequest?
    private(set) var slashMenu: SlashMenu?
    var mentionMenu: MentionMenu?
    /// Target to the pages that link to it.
    private(set) var linkSources: [UUID: Set<UUID>] = [:]
    private(set) var textSelection: TextSelection?
    var blockSelection: BlockSelection?
    var parkedCaret: ParkedCaret?
    @ObservationIgnored var selectionSerial = 0
    /// Position of the block rows on screen, for selecting with the mouse.
    @ObservationIgnored let blockRows = BlockRowRegistry()
    /// Identifier of the folder. Images and files only exist in their own.
    private(set) var workspaceID: UUID?
    var linkRequest: LinkRequest?
    var isSidebarVisible = true
    @ObservationIgnored var dragged: DraggedItem?
    /// Chosen view per database. Deliberately not in the file, otherwise switching would cause conflicts.
    var selectedViews: [UUID: UUID] = [:]
    /// Displayed month per calendar view. Without an entry, the current one applies.
    var calendarMonths: [UUID: CalendarMonth] = [:]
    /// Cell that is currently being typed in.
    var cellEdit: CellEdit?
    @ObservationIgnored var stepGroup: UUID?
    /// The workspace is currently unreadable, for example because the volume is missing.
    private(set) var workspaceWarning: String?
    var expandedPages: Set<UUID> = []
    var errorMessage: String?
    var isSearchPresented = false
    /// Search within the open page. nil while the search bar is hidden.
    var pageFind: PageFind?
    @ObservationIgnored var findSerial = 0

    private var pages: [UUID: PageState] = [:] { didSet { cachedIndex = nil } }
    @ObservationIgnored private var cachedIndex: PageIndex?
    /// Most recently created relation for which Folio offers a reverse property.
    var reverseOffer: ReverseOffer?
    private var conflicts: [ConflictNote] = []
    private var unresolvedVersions: Set<UUID> = []

    @ObservationIgnored private let saveDelay: Duration
    @ObservationIgnored private(set) var store: (any WorkspaceStore)?
    @ObservationIgnored private var presenter: WorkspacePresenter?
    @ObservationIgnored private var delayedSaves: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var activeSaves: [UUID: Task<UUID, Never>] = [:]
    @ObservationIgnored private var delayedReload: Task<Void, Never>?
    /// Workspace that is being read again right now. A hanging read of an earlier one does not count.
    @ObservationIgnored private var reloadingSerial: Int?
    @ObservationIgnored private var reloadsAfterImport = false
    @ObservationIgnored private var needsReload = false
    /// Increases with every write of our own and invalidates older reads.
    @ObservationIgnored private var writeCount = 0
    @ObservationIgnored private var focusSerial = 0
    /// Increases when another workspace opens. Results of older operations then no longer belong here.
    @ObservationIgnored private var workspaceSerial = 0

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

    /// A failure leaves the previously opened workspace in place.
    func open(store newStore: any WorkspaceStore, name: String, presenter newPresenter: WorkspacePresenter? = nil) async {
        guard phase != .opening else { return }
        let failed = isBusy ? [] : await flushAll()
        // Saving takes time, so something else may have started.
        guard phase != .opening else { return }
        guard !isBusy else {
            errorMessage = L("Folio kopiert, importiert oder räumt gerade auf. Warte, bis das fertig ist, und wechsle dann den Ordner.")
            return
        }
        guard failed.isEmpty else {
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
            workspaceSerial += 1
            needsReload = false
            workspaceName = name
            pages = [:]
            cellEdit = nil
            reverseOffer = nil
            conflicts = []
            expandedPages = []
            clearSelection()
            storagePhase = nil
            versionHistory = nil
            workspaceWarning = nil
            workspaceID = snapshot.workspaceID
            apply(snapshot)
            phase = .ready
        } catch {
            phase = previousPhase
            errorMessage = describe(error)
        }
    }

    /// Work that belongs to the open workspace and must finish before another one opens.
    var isBusy: Bool { importPhase != nil || filesBeingAdded > 0 || isDuplicating || storagePhase == .working }

    /// Files or pages are being written, so quitting now would leave them incomplete.
    var isWriting: Bool {
        if case .writing = importPhase { return true }
        return filesBeingAdded > 0 || isDuplicating
    }

    func scheduleReload() {
        delayedReload?.cancel()
        delayedReload = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { await reload() }
        }
    }

    func reload() async {
        guard phase == .ready, store != nil else { return }
        let serial = workspaceSerial
        guard reloadingSerial != serial else { needsReload = true; return }
        reloadingSerial = serial
        defer { if reloadingSerial == serial { reloadingSerial = nil } }
        repeat {
            // Every imported page would make the state that was just read outdated.
            if case .writing = importPhase { reloadsAfterImport = true; return }
            if isDuplicating { reloadsAfterDuplicating = true; return }
            needsReload = false
            guard let store else { return }
            let before = writeCount
            do {
                let snapshot = try await store.load()
                guard serial == workspaceSerial else { return }
                if writeCount != before || !activeSaves.isEmpty {
                    // The state that was read can be older than a save of our own.
                    for save in activeSaves.values { _ = await save.value }
                    guard serial == workspaceSerial else { return }
                    needsReload = true
                } else {
                    apply(snapshot)
                    workspaceWarning = nil
                }
            } catch {
                guard serial == workspaceSerial else { return }
                workspaceWarning = describe(error)
            }
        } while needsReload
    }

    private func apply(_ snapshot: WorkspaceSnapshot) {
        let loaded = Dictionary(uniqueKeysWithValues: snapshot.pages.map { ($0.page.id, $0) })
        for (id, page) in loaded {
            if let state = pages[id], state.isDirty || state.fingerprint == page.fingerprint { continue }
            if keepsForTyping(id) { continue }
            pages[id] = PageState(page)
        }
        for (id, state) in pages where loaded[id] == nil && !state.isDirty && !keepsForTyping(id) {
            pages[id] = nil
            if selectedPageID == id { clearSelection() }
        }
        problems = snapshot.problems
        unresolvedVersions = snapshot.unresolvedConflicts
        rebuildTree()
        refreshUntouchedCell()
        if let selectedPageID { refreshLinks(of: selectedPageID) }
    }

    /// The page stays at the state the typed text is based on. Saving then notices the change outside and keeps both versions.
    private func keepsForTyping(_ id: UUID) -> Bool {
        guard let edit = cellEdit, edit.pageID == id, edit.isChanged else { return false }
        cellEdit?.missedChange = true
        return true
    }

    func requestDownload(_ problem: PageProblem) async {
        do {
            try await store?.requestDownload(fileName: problem.fileName)
        } catch {
            errorMessage = describe(error)
        }
    }

    // MARK: Pages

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
        // With a way out in case pages form a cycle.
        var visited: Set = [id]
        var parent = pages[id]?.draft.parentID
        while let current = parent, visited.insert(current).inserted {
            expandedPages.insert(current)
            parent = pages[current]?.draft.parentID
        }
    }

    private func clearSelection() {
        selectedPageID = nil
        pageFind = nil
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
        let serial = workspaceSerial
        do {
            var page = Page(parentID: parentID)
            page.position = PageTree.move(page.id, .lastChild(of: parentID), in: drafts)?.positions[page.id] ?? 0
            configure(&page)
            let loaded = try await store.create(page)
            guard serial == workspaceSerial else { return nil }
            writeCount += 1
            pages[page.id] = PageState(loaded)
            rebuildTree()
            return page.id
        } catch {
            errorMessage = describe(error)
            return nil
        }
    }

    /// Copies a page including subpages and entries and places it right after the original.
    func duplicatePage(_ id: UUID) async {
        guard phase == .ready, !isDuplicating, let original = page(id), !isInTrash(id) else { return }
        commitCell()
        let title = Page.conflictTitle(for: page(id)?.title ?? original.title, suffix: L("Kopie"))
        var copies = Page.duplicates(of: id, title: title, in: drafts)
        guard let top = copies.first, let move = PageTree.move(top.id, .after(id), in: drafts + [top]) else { return }
        copies[0].position = move.positions[top.id] ?? top.position
        for (sibling, position) in move.positions where sibling != top.id { mutate(sibling, .untracked) { $0.position = position } }
        // Continue in the copy, unless something else was opened in the meantime.
        if await write(copies), selectedPageID == id { select(top.id) }
    }

    /// Creates a page, or an entry in the database of the template.
    func createPage(fromTemplate id: UUID) async {
        guard phase == .ready, !isDuplicating, page(id)?.isTemplate == true, !isInTrash(id) else { return }
        commitCell()
        guard let template = page(id) else { return }
        var copies = Page.duplicates(of: id, title: template.title, in: drafts)
        guard var top = copies.first else { return }
        top.isTemplate = false
        if let database = databasePage(of: template) {
            // Values of the template take precedence over those from the filters of the view.
            if let view = currentView(of: database.id) { top.values = database.database?.defaults(for: view).merging(top.values) { $1 } ?? top.values }
        } else {
            top.parentID = nil
        }
        top.position = PageTree.move(top.id, .lastChild(of: top.parentID), in: drafts)?.positions[top.id] ?? 0
        copies[0] = top
        let previous = selectedPageID
        guard await write(copies), selectedPageID == previous else { return }
        select(top.id)
        focusTitle(of: top.id)
    }

    /// Writes the copies, the topmost first. Returns whether at least that one exists.
    private func write(_ copies: [Page]) async -> Bool {
        guard let store else { return false }
        isDuplicating = true
        var written: [LoadedPage] = []
        do {
            for copy in copies {
                written.append(try await store.create(copy))
                writeCount += 1
            }
        } catch {
            errorMessage = written.isEmpty
                ? describe(error)
                : L("Die Kopie ist unvollständig: \(String(written.count)) von \(String(copies.count)) Seiten wurden angelegt. \(describe(error))")
        }
        // Adopt all pages at once, otherwise the page tree would be rebuilt for every page.
        for loaded in written { pages[loaded.page.id] = PageState(loaded) }
        rebuildTree()
        isDuplicating = false
        if reloadsAfterDuplicating {
            reloadsAfterDuplicating = false
            scheduleReload()
        }
        return !written.isEmpty
    }

    var drafts: [Page] { pages.values.map(\.draft) }
    /// Drafts and all states that undo and redo can bring back.
    var pagesInMemory: [Page] { pages.values.flatMap { [$0.draft] + $0.history.pages } }

    /// Basis for relations and rollups, cached until the next change.
    var pageIndex: PageIndex {
        let all = drafts
        if let cachedIndex { return cachedIndex }
        let index = PageIndex(all, untitled: L("Ohne Titel"))
        cachedIndex = index
        return index
    }

    /// Inserts current titles into the links. Does not count as a change; it is only written with the next edit.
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
        templateIDs = PageTree.templateIDs(in: all)
        trash = all.filter { $0.trashedAt != nil }.sorted { ($0.trashedAt!, $0.id.uuidString) > ($1.trashedAt!, $1.id.uuidString) }
    }

    /// From the topmost page down to the parent page.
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

    /// Swaps the page with the previous or next one on the same level.
    func movePage(_ id: UUID, by step: Int) {
        guard let page = page(id) else { return }
        let siblings = drafts.filter { $0.parentID == page.parentID && !trashedIDs.contains($0.id) && $0.isTemplate == page.isTemplate }.sorted(by: PageTree.precedes)
        guard let index = siblings.firstIndex(where: { $0.id == id }), siblings.indices.contains(index + step) else { return }
        let target = siblings[index + step].id
        movePage(id, step < 0 ? .before(target) : .after(target))
    }

    // MARK: Import

    /// Import in progress. nil hides the dialog.
    var importPhase: ImportPhase? {
        didSet {
            guard importPhase == nil, reloadsAfterImport else { return }
            reloadsAfterImport = false
            scheduleReload()
        }
    }
    /// Set while the cleanup dialog is open.
    var storagePhase: StoragePhase?
    /// Set while the version history is open.
    var versionHistory: VersionHistory?
    /// Files that are currently being copied into the workspace.
    var filesBeingAdded = 0
    /// Copies of a page are being written.
    private(set) var isDuplicating = false
    @ObservationIgnored private var reloadsAfterDuplicating = false
    /// Read-only copy that the preview is currently showing.
    var previewURL: URL?
    @ObservationIgnored let previewFolder = FileManager.default.temporaryDirectory.appending(path: "FolioPreview-\(UUID().uuidString)", directoryHint: .isDirectory)
    @ObservationIgnored var importTask: Task<Void, Never>?

    /// Creates finished pages including images and files. What has already been created remains after cancelling or an error.
    func writeImport(_ plan: ImportPlan, root: Page, progress: (Int) -> Void) async -> (count: Int, failure: ImportFailure?) {
        guard let store else { return (0, .error(L("Es ist kein Workspace geöffnet."))) }
        var written: [LoadedPage] = []
        var names: [String: String] = [:]
        var failure: ImportFailure?
        // Adopt all pages at once, otherwise the page tree would be rebuilt for every page.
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

    // MARK: Trash

    func isInTrash(_ id: UUID) -> Bool { trashedIDs.contains(id) }

    func moveToTrash(_ id: UUID) {
        // Whole seconds, because the file does not store fractions.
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

    /// Deletes the page including subpages. The store makes a local backup of every file first.
    func deletePermanently(_ id: UUID) async {
        guard let store, isInTrash(id) else { return }
        let serial = workspaceSerial
        // The page itself last: after an error the rest can still be found in the trash.
        let ids = PageTree.subtreeIDs(of: id, in: drafts).subtracting([id]) + [id]
        do {
            for pageID in ids {
                let knownConflicts = conflicts.count
                guard await flush(pageID) else { throw WorkspaceError.changedExternally }
                guard serial == workspaceSerial else { return }
                guard conflicts.count == knownConflicts, let state = pages[pageID], !state.isDirty else {
                    throw WorkspaceError.changedExternally
                }
                try await store.delete(pageID, basedOn: state.fingerprint)
                guard serial == workspaceSerial else { return }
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

    // MARK: Images

    func imageData(_ name: String) async throws -> Data {
        guard let store else { throw WorkspaceError.notOpened }
        return try await store.assetData(name)
    }

    private func storeImage(_ data: Data, fileExtension: String) async -> String? {
        guard let store else { return nil }
        let serial = workspaceSerial
        do {
            let name = try await store.addAsset(data, fileExtension: fileExtension)
            return serial == workspaceSerial ? name : nil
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

    // MARK: Editing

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
        // Cells have no block types, so neither shortcuts nor the block menu.
        if page(id)?.index(of: blockID) == nil {
            // Links only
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

    /// Converts shortcuts such as "# " while typing. A step of its own, so that undo brings back what was typed.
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

    /// Sets the block type and the caret. After a divider, writing continues in a new paragraph.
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

    /// Plus button next to a block: provide an empty paragraph and open the block menu.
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

    /// Creates a subpage and links it at the position of the block.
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

    // MARK: Formatting

    func selectionChanged(_ selection: TextSelection?, in blockID: UUID) {
        // The message from a block that lost focus must not clear the new selection.
        if selection == nil, textSelection?.blockID != blockID { return }
        if selection != textSelection { textSelection = selection }
    }

    func toggleStyle(_ style: TextStyle, value: String? = nil, in range: NSRange, block blockID: UUID, of id: UUID) {
        guard range.length > 0 else { return }
        change(blockID, of: id) {
            if $0.kind != .code { $0.content = $0.content.toggling(style, value: value, in: range.lowerBound..<range.upperBound) }
        }
    }

    /// nil removes the style.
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

    // MARK: Undo

    func undo() { stepHistory(.undo) }
    func redo() { stepHistory(.redo) }

    /// Takes the most recent step made on the open page. That includes cells and relations of other pages.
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
            // Older states still carry earlier titles.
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
        // Caret after the changed position.
        let new = Array(changed.text.utf16), old = Array((known[changed.id]?.text ?? "").utf16)
        let suffix = zip(new.reversed(), old.reversed()).prefix { $0 == $1 }.count
        focus(.block(changed.id), of: id, at: new.count - suffix)
    }

    // MARK: Keyboard

    static func isEditable(_ block: Block) -> Bool { block.kind.hasText && (block.kind != .image || block.asset != nil) }

    /// First text view going down; for a table, its first cell.
    static func firstField(in blocks: some Sequence<Block>) -> EditorField? {
        blocks.lazy.compactMap { block in block.table.map { .block($0.rows[0][0].id) } ?? (isEditable(block) ? .block(block.id) : nil) }.first
    }

    /// Next text view going up; for a table, the first cell of the last row.
    static func lastField(in blocks: some Collection<Block>) -> EditorField? {
        Array(blocks).reversed().lazy
            .compactMap { block in block.table.map { .block($0.rows[$0.rows.count - 1][0].id) } ?? (isEditable(block) ? .block(block.id) : nil) }.first
    }

    /// Click below the text: continue writing in an empty paragraph at the end.
    func focusEnd(of id: UUID) {
        guard let page = page(id) else { return }
        if let last = page.visibleBlocks.last, last.kind == .paragraph, last.text.isEmpty {
            return focus(.block(last.id), of: id)
        }
        let new = Block()
        mutate(id) { $0.blocks.append(new) }
        focus(.block(new.id), of: id)
    }

    /// Returns false if the text view should handle the key itself.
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
            // No text follows below the title. Return should not insert a line break even so.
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

    /// After a conflict, input can still carry the ID of the original.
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
        if after.title != before.title || after.icon != before.icon || after.isFavorite != before.isFavorite || after.isTemplate != before.isTemplate
            || after.position != before.position || after.parentID != before.parentID || after.trashedAt != before.trashedAt {
            rebuildTree()
        } else if after.linkTargets != before.linkTargets {
            linkSources = Backlinks.index(drafts)
        }
        scheduleSave(id)
    }

    // MARK: Saving

    func status(of id: UUID) -> SaveStatus {
        guard let state = pages[id] else { return .saved }
        if let failure = state.failure { return .failed(failure) }
        if state.isDirty { return .saving }
        return conflict(for: id) != nil || hasUnresolvedVersions(id) ? .conflict : .saved
    }

    /// Status shown while the page is open. Problems of other pages count too, since cells and the sidebar change pages without opening them.
    func overallStatus(of id: UUID?) -> SaveStatus {
        let own = id.map(status) ?? .saved
        if case .failed = own { return own }
        if let failure = pages.values.lazy.compactMap(\.failure).first { return .failed(failure) }
        return own == .saved && !otherConflicts(than: id).isEmpty ? .conflict : own
    }

    func otherFailures(than id: UUID?) -> [Page] {
        pages.filter { $0.key != id && $0.value.failure != nil }.map(\.value.draft).sorted { ($0.title, $0.id.uuidString) < ($1.title, $1.id.uuidString) }
    }

    func otherConflicts(than id: UUID?) -> [ConflictNote] {
        conflicts.filter { $0.copyID != id && $0.originalID != id && pages[$0.copyID] != nil }
    }

    func conflict(for id: UUID) -> ConflictNote? { conflicts.last { $0.copyID == id || $0.originalID == id } }
    /// Subpages and entries whose parent was deleted elsewhere while it was being edited here.
    func abandonedSubpages(of note: ConflictNote) -> [Page] {
        // An unreadable original still owns them.
        guard pages[note.originalID] == nil, pages[note.copyID] != nil,
              !problems.contains(where: { $0.fileName.hasPrefix(note.originalID.uuidString) }) else { return [] }
        return drafts.filter { $0.parentID == note.originalID }
    }

    func adoptSubpages(of note: ConflictNote) {
        for page in abandonedSubpages(of: note) { mutate(page.id, .untracked) { $0.parentID = note.copyID } }
    }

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

    /// Saves until the latest draft is on disk or an attempt fails.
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

    /// Returns the pages that could not be saved.
    func flushAll() async -> [UUID] {
        repeat {
            commitCell()
            for id in Set(pages.filter(\.value.isDirty).keys).union(activeSaves.keys) { await flush(id) }
            // Saving takes time in which someone may have typed into a cell.
        } while cellEdit?.isChanged == true
        return pages.filter(\.value.isDirty).map(\.key)
    }

    /// Exactly one save operation. If one is already running for the page, it is awaited.
    /// Returns the ID under which the draft exists afterwards.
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
        let serial = workspaceSerial
        do {
            let outcome = try await store.save(sent.draft, basedOn: sent.fingerprint)
            guard serial == workspaceSerial else { return id }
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
            if serial == workspaceSerial { pages[id]?.failure = describe(error) }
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
        moved.history.reassign(from: id, to: copyID, suffix: L("Konfliktkopie"))
        moved.draft.revision = copy.page.revision
        moved.draft.title = state.draft.title == sentTitle
            ? copy.page.title
            : Page.conflictTitle(for: state.draft.title, suffix: L("Konfliktkopie"))
        pages[copyID] = moved
        pages[id] = current.map(PageState.init)
        conflicts.append(ConflictNote(originalID: id, copyID: copyID))
        if selectedPageID == id { selectedPageID = copyID }
        if cellEdit?.pageID == id { cellEdit?.pageID = copyID }
        if blockSelection?.pageID == id { blockSelection?.pageID = copyID }
        if let request = focusRequest, request.pageID == id {
            focus(request.field, of: copyID, at: request.utf16Offset)
        }
        delayedSaves.removeValue(forKey: id)?.cancel()
        if moved.isDirty { scheduleSave(copyID) }
        rebuildTree()
        // An unreadable original only appears among the problem files after reading again.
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
