import AppKit
import SwiftUI

/// Fehler und Konflikte einer Seite, jeweils mit einer möglichen Aktion.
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
}
