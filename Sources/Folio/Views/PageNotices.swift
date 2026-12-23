import AppKit
import FolioCore
import SwiftUI

/// Errors and conflicts of a page, each with a possible action.
struct PageNotices: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID

    var body: some View {
        VStack(spacing: 8) {
            if model.isInTrash(pageID) {
                notice(
                    L("Im Papierkorb"), L("Diese Seite ist gelöscht. Du kannst sie wiederherstellen oder endgültig löschen."),
                    symbol: "trash"
                ) {
                    Button(L("Wiederherstellen")) { model.restore(pageID) }
                    DeleteButton(pageID: pageID)
                }
            }
            if let page = model.page(pageID), page.isTemplate, !model.isInTrash(pageID) {
                let isEntry = model.databasePage(of: page) != nil
                notice(
                    L("Vorlage"),
                    isEntry ? L("Neue Einträge aus dieser Vorlage übernehmen Inhalt und Werte.") : L("Neue Seiten aus dieser Vorlage übernehmen Inhalt und Unterseiten."),
                    symbol: "doc.on.doc"
                ) {
                    Button(isEntry ? L("Neuer Eintrag aus Vorlage") : L("Neue Seite aus Vorlage")) { Task { await model.createPage(fromTemplate: pageID) } }
                        .disabled(model.isDuplicating)
                }
            }
            if case .failed(let message) = model.status(of: pageID) {
                notice(L("Speichern fehlgeschlagen"), message + " " + L("Dein Entwurf ist noch geöffnet."), symbol: "xmark.octagon") {
                    Button(L("Erneut versuchen")) { Task { await model.flush(pageID) } }
                    Button(L("Rettungskopie sichern")) {
                        Task {
                            if let url = await model.writeRescueCopy(of: pageID) {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }
                        }
                    }
                }
            }
            OtherPageNotices(pageID: pageID)
            if let note = model.conflict(for: pageID) {
                let isCopy = note.copyID == pageID
                let otherID = isCopy ? note.originalID : note.copyID
                let otherExists = model.page(otherID) != nil
                notice(
                    L("Konflikt"),
                    isCopy
                        ? (otherExists
                            ? L("Die Seite wurde außerhalb geändert. Du bearbeitest deine Fassung als Konfliktkopie, das Original ist unverändert.")
                            : L("Das Original wurde außerhalb gelöscht oder ist nicht lesbar. Deine Fassung liegt in dieser Konfliktkopie."))
                        : L("Dies ist die außerhalb geänderte Fassung. Deine Änderungen liegen in der Konfliktkopie."),
                    symbol: "exclamationmark.triangle"
                ) {
                    if otherExists {
                        Button(isCopy ? L("Original zeigen") : L("Konfliktkopie zeigen")) { model.select(otherID) }
                    }
                    let abandoned = model.abandonedSubpages(of: note)
                    if !abandoned.isEmpty {
                        Button(L("Unterseiten übernehmen (\(String(abandoned.count)))")) { model.adoptSubpages(of: note) }
                    }
                    Button(L("Hinweis ausblenden")) { model.dismissConflict(note) }
                }
            }
            if model.hasUnresolvedVersions(pageID) {
                notice(
                    L("Ungelöste iCloud-Versionen"),
                    L("Das System bewahrt weitere Fassungen dieser Seite auf. Folio löscht keine davon und löst den Konflikt nicht selbst auf."),
                    symbol: "exclamationmark.icloud"
                ) { EmptyView() }
            }
        }
    }
}

/// Problems of pages that are not open. Without an open page these are all of them.
struct OtherPageNotices: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID?

    var body: some View {
        VStack(spacing: 8) {
            let failures = model.otherFailures(than: pageID)
            if let first = failures.first {
                notice(
                    L("Andere Seiten sind nicht gespeichert"),
                    L("Betroffen: \(names(failures)). Die Änderungen sind noch geöffnet, aber nicht im Ordner."), symbol: "xmark.octagon"
                ) {
                    Button(L("Erneut versuchen")) { Task { for page in failures { await model.flush(page.id) } } }
                    Button(L("Seite zeigen")) { model.select(first.id) }
                }
            }
            let conflicts = model.otherConflicts(than: pageID)
            if let first = conflicts.first {
                notice(
                    L("Konflikt auf anderen Seiten"),
                    L("Außerhalb geändert. Deine Fassung liegt in: \(names(conflicts.compactMap { model.page($0.copyID) }))."),
                    symbol: "exclamationmark.triangle"
                ) {
                    Button(L("Konfliktkopie zeigen")) { model.select(first.copyID) }
                    Button(L("Hinweis ausblenden")) { conflicts.forEach(model.dismissConflict) }
                }
            }
        }
    }

    private func names(_ pages: [Page]) -> String {
        pages.prefix(5).map { displayTitle($0.title) }.joined(separator: ", ") + (pages.count > 5 ? " …" : "")
    }
}

private func notice(
    _ title: String, _ message: String, symbol: String, @ViewBuilder actions: () -> some View
) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Label(title, systemImage: symbol).font(.headline)
        Text(verbatim: message).fixedSize(horizontal: false, vertical: true)
        HStack { actions() }
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.theme(Theme.background(.gray)), in: .rect(cornerRadius: 6))
}
