import FolioCore
import SwiftUI

/// Preview and progress of an import.
struct ImportView: View {
    @Environment(WorkspaceModel.self) private var model
    @State private var showsWarnings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch model.importPhase {
            case .reading(let name):
                title(L("„\(name)“ wird gelesen …"))
                ProgressView().progressViewStyle(.linear)
                buttons { EmptyView() }
            case .preview(let name, let plan): preview(name, plan)
            case .writing(let done, let total):
                title(L("Import läuft …"))
                ProgressView(value: Double(done), total: Double(max(total, 1))) {
                    Text(verbatim: L("\(String(done)) von \(String(total)) Seiten")).monospacedDigit()
                }
                buttons { EmptyView() }
            case nil: EmptyView()
            }
        }
        .padding(24)
        .frame(width: 460)
        .interactiveDismissDisabled()
    }

    private func title(_ text: String) -> some View { Text(verbatim: text).font(.headline).lineLimit(2) }

    @ViewBuilder
    private func preview(_ name: String, _ plan: ImportPlan) -> some View {
        title(plan.isNotion ? L("Notion-Export „\(name)“") : name)
        if plan.pages.isEmpty {
            Text(verbatim: L("Hier sind keine Markdown- oder CSV-Dateien und kein Notion-Export."))
        } else {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                count(plan.pageCount, L("Seiten"), "doc.text")
                if plan.databaseCount > 0 { count(plan.databaseCount, L("Datenbanken"), "tablecells") }
                if plan.imageCount > 0 { count(plan.imageCount, L("Bilder"), "photo") }
                if plan.fileCount > 0 { count(plan.fileCount, L("Dateien"), "paperclip") }
            }
            Text(verbatim: L("Alles landet unter einer neuen Seite. Vorhandene Seiten und die Quelle bleiben unverändert."))
                .font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
        }
        if !plan.warnings.isEmpty {
            Button { showsWarnings.toggle() } label: {
                Label(L("Hinweise: \(String(plan.warnings.count))"), systemImage: "exclamationmark.triangle")
            }
            .buttonStyle(HoverButtonStyle())
            .accessibilityValue(showsWarnings ? L("Aufgeklappt") : L("Zugeklappt"))
            if showsWarnings {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(plan.warnings.enumerated()), id: \.offset) { _, warning in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: warning.path).font(.system(size: 12, weight: .medium))
                                Text(verbatim: describe(warning.reason)).font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 180)
            }
        }
        buttons {
            Button(L("Importieren")) { model.startImport() }
                .keyboardShortcut(.defaultAction)
                .disabled(plan.pages.isEmpty)
        }
    }

    private func count(_ number: Int, _ label: String, _ symbol: String) -> some View {
        GridRow {
            Image(systemName: symbol).foregroundStyle(.theme(Theme.secondaryText)).accessibilityHidden(true)
            Text(verbatim: "\(label): \(number)")
        }
    }

    private func buttons(@ViewBuilder _ action: () -> some View) -> some View {
        HStack {
            Spacer()
            Button(L("Abbrechen"), role: .cancel) { model.cancelImport() }.keyboardShortcut(.cancelAction)
            action()
        }
    }
}
