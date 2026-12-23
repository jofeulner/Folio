import FolioCore
import Foundation

enum ImportPhase {
    case reading(String)
    case preview(String, ImportPlan)
    case writing(done: Int, total: Int)
}

enum ImportFailure: Equatable {
    case cancelled
    case error(String)
}

extension WorkspaceModel {
    /// Reads the source and then shows the preview. Writes nothing.
    func prepareImport(_ urls: [URL], temporaryRoot: URL = FileManager.default.temporaryDirectory) {
        guard phase == .ready, importPhase == nil, let first = urls.first else { return }
        let name = urls.count == 1 ? first.lastPathComponent : L("\(String(urls.count)) Dateien")
        var options = ImportOptions()
        options.untitled = L("Ohne Titel")
        options.tableName = L("Tabelle")
        options.boardName = L("Board")
        options.temporaryRoot = temporaryRoot
        importPhase = .reading(name)
        importTask = Task { [options] in
            let work = Task.detached { try ImportReader.plan(urls, options: options) }
            do {
                let plan = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                if Task.isCancelled { return Self.cleanUp(plan) }
                importPhase = .preview(name, plan)
            } catch {
                if Task.isCancelled { return }
                importPhase = nil
                errorMessage = describe(error)
            }
        }
    }

    /// While reading and in the preview this discards everything; while writing it stops after the current page.
    func cancelImport() {
        importTask?.cancel()
        switch importPhase {
        case .preview(_, let plan):
            Self.cleanUp(plan)
            importPhase = nil
        case .reading: importPhase = nil
        case .writing, nil: break
        }
    }

    func startImport() {
        guard case .preview(let name, let plan) = importPhase, !plan.pages.isEmpty else { return }
        importPhase = .writing(done: 0, total: plan.pages.count)
        importTask = Task { await performImport(plan, name: name) }
    }

    private func performImport(_ plan: ImportPlan, name: String) async {
        let date = Date().formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "de_DE")))
        var root = Page(id: plan.rootID, title: L("Import \(date)"))
        // Already in the file in case Folio quits during the import.
        root.blocks = [Block(text: L("Dieser Import aus „\(name)“ wurde nicht abgeschlossen."))]
        let result = await writeImport(plan, root: root) { importPhase = .writing(done: $0, total: plan.pages.count) }
        mutate(plan.rootID, .untracked) { $0.blocks = Self.report(plan, name: name, written: result.count, failure: result.failure) }
        Self.cleanUp(plan)
        importPhase = nil
        if page(plan.rootID) != nil { select(plan.rootID) }
        if case .error(let message) = result.failure { errorMessage = message }
        await flush(plan.rootID)
    }

    private static func cleanUp(_ plan: ImportPlan) {
        if let folder = plan.temporaryFolder { try? FileManager.default.removeItem(at: folder) }
    }

    private static func report(_ plan: ImportPlan, name: String, written: Int, failure: ImportFailure?) -> [Block] {
        var blocks = [Block(text: L("Importiert aus „\(name)“. Übernommen: \(String(written)) von \(String(plan.pages.count)) Seiten."))]
        switch failure {
        case .cancelled: blocks.append(Block(text: L("Der Import wurde abgebrochen. Die übrigen Seiten fehlen.")))
        case .error(let message): blocks.append(Block(text: L("Der Import ist gescheitert, die übrigen Seiten fehlen: \(message)")))
        case nil: break
        }
        let warnings = plan.warnings
        if !warnings.isEmpty {
            blocks.append(Block(kind: .heading3, text: L("Hinweise")))
            // The report should remain a usable page even with a great many warnings.
            blocks += warnings.prefix(500).map { Block(kind: .bulleted, text: "\($0.path): \(describe($0.reason))") }
            if warnings.count > 500 { blocks.append(Block(text: L("Weitere Hinweise: \(String(warnings.count - 500))"))) }
        }
        return blocks + [Block()]
    }
}
