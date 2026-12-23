import AppKit
import FolioCore
import SwiftUI

/// Speicherbedarf von Sicherungen und ungenutzten Dateien. Gelöscht wird erst nach Bestätigung.
struct StorageView: View {
    private enum Cleanup { case backups, assets }

    @Environment(WorkspaceModel.self) private var model
    @State private var pending: Cleanup?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(verbatim: L("Speicher aufräumen")).font(.headline)
            switch model.storagePhase {
            case .ready(let overview):
                backups(overview.backups)
                assets(overview.unusedAssets)
            case .working, nil:
                ProgressView(L("Speicher wird geprüft …")).progressViewStyle(.linear)
            }
            HStack {
                Spacer()
                Button(L("Fertig")) { model.closeStorage() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.storagePhase == .working)
            }
        }
        .padding(24)
        .frame(width: 460)
        .interactiveDismissDisabled()
        .confirmationDialog(
            pending == .assets ? L("Ungenutzte Dateien in den Papierkorb legen?") : L("Ältere Sicherungen endgültig löschen?"),
            isPresented: Binding { pending != nil } set: { if !$0 { pending = nil } },
            presenting: pending
        ) { cleanup in
            switch cleanup {
            case .backups: Button(L("Endgültig löschen"), role: .destructive) { Task { await model.thinBackups() } }
            case .assets: Button(L("In den Papierkorb legen"), role: .destructive) { Task { await model.trashUnusedAssets() } }
            }
            Button(L("Abbrechen"), role: .cancel) {}
        } message: { cleanup in
            switch cleanup {
            case .backups:
                Text(verbatim: L("Zwischenstände von früheren Tagen lassen sich danach nicht wiederherstellen. Die Seiten selbst ändern sich nicht."))
            case .assets:
                Text(verbatim: L("Ältere Sicherungen können diese Dateien noch nennen. Liegt der Workspace in iCloud Drive, verschwinden sie auch auf deinen anderen Macs. Gleiche vorher alle Macs ab."))
            }
        }
    }

    private func backups(_ report: BackupReport) -> some View {
        section(
            L("Sicherungen auf diesem Mac"), summary(report.total),
            L("Beim Ausdünnen bleiben alle Sicherungen der letzten 24 Stunden und davor die neueste je Seite und Tag. Rettungskopien bleiben immer.")
        ) {
            Button(L("Ausdünnen …")) { pending = .backups }.disabled(report.removable.isEmpty)
            Text(verbatim: L("Entbehrlich: \(summary(report.removable))")).font(.system(size: 12))
        }
    }

    @ViewBuilder
    private func assets(_ files: [StoredFile]?) -> some View {
        if let files {
            section(
                L("Ungenutzte Bilder und Dateien"), summary(files),
                L("Keine Seite nennt sie, auch nicht im Papierkorb. Dateien aus den letzten 7 Tagen sind nicht dabei.")
            ) {
                Button(L("In den Papierkorb …")) { pending = .assets }.disabled(files.isEmpty)
                Button(L("Im Finder zeigen")) { NSWorkspace.shared.activateFileViewerSelecting(files.map(\.url)) }.disabled(files.isEmpty)
            }
        } else {
            section(
                L("Ungenutzte Bilder und Dateien"), L("Nicht geprüft"),
                L("Mindestens eine Seite ist nicht lesbar, noch nicht geladen oder hat ungelöste iCloud-Versionen. Sie könnte Dateien brauchen, die ungenutzt wirken.")
            ) { EmptyView() }
        }
    }

    private func summary(_ files: [StoredFile]) -> String {
        guard !files.isEmpty else { return L("keine") }
        let size = files.reduce(0) { $0 + $1.size }.formatted(.byteCount(style: .file))
        return "\(files.count) · \(size)"
    }

    private func section(_ title: String, _ value: String, _ note: String, @ViewBuilder _ actions: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: title).font(.system(size: 13, weight: .medium))
                Spacer()
                Text(verbatim: value).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            Text(verbatim: note)
                .font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
            HStack { actions() }
        }
    }
}
