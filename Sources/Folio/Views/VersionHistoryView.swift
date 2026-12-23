import FolioCore
import SwiftUI

/// Earlier versions of a page with a read-only preview.
struct VersionHistoryView: View {
    let history: VersionHistory
    @Environment(WorkspaceModel.self) private var model
    @State private var showsAll = false

    private var shown: [PageVersion] {
        showsAll ? history.versions : PageVersion.condensed(history.versions)
    }

    private var days: [(day: Date, versions: [PageVersion])] {
        Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, versions: $0.value.sorted { $0.id > $1.id }) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(verbatim: L("Versionsverlauf")).font(.headline).accessibilityAddTraits(.isHeader)
                Text(verbatim: L("Die Uhrzeit nennt, bis wann eine Fassung galt."))
                    .font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText))
            }
            .padding(.vertical, 14)
            Divider()
            if history.versions.isEmpty {
                ContentUnavailableView(
                    L("Noch keine früheren Fassungen"), systemImage: "clock.arrow.circlepath",
                    description: Text(verbatim: L("Folio sichert auf diesem Mac jede Fassung, bevor eine neuere sie ersetzt."))
                )
                .frame(maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    list.frame(width: 230)
                    Divider()
                    preview.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            footer
        }
        .frame(width: 860, height: 600)
        .background(.theme(Theme.popup))
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            List(selection: Binding { history.selected } set: { version in
                if let version { Task { await model.selectVersion(version) } }
            }) {
                ForEach(days, id: \.day) { day in
                    Section(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "de_DE")))) {
                        ForEach(day.versions) { version in
                            Text(verbatim: L("bis \(version.date.formatted(.dateTime.hour().minute().second().locale(Locale(identifier: "de_DE"))))"))
                                .monospacedDigit()
                                .tag(version)
                        }
                    }
                }
            }
            .accessibilityLabel(L("Frühere Fassungen"))
            Toggle(L("Alle Zwischenstände"), isOn: $showsAll)
                .toggleStyle(.checkbox)
                .help(L("Sonst zeigt Folio je zehn Minuten nur die neueste Fassung."))
                .padding(12)
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let page = history.preview {
            ScrollView { PagePreview(page: page).padding(28).frame(maxWidth: .infinity, alignment: .leading) }
                .background(.theme(Theme.page))
        } else if let failure = history.failure {
            ContentUnavailableView(L("Diese Fassung ist nicht lesbar"), systemImage: "exclamationmark.triangle", description: Text(verbatim: failure))
        } else {
            ProgressView()
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text(verbatim: L("Nur Fassungen von diesem Mac. Beim Wiederherstellen bleibt der jetzige Stand als Fassung erhalten."))
                .font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(L("Schließen")) { model.versionHistory = nil }.keyboardShortcut(.cancelAction)
            Button(L("Wiederherstellen")) { Task { await model.restoreSelectedVersion() } }
                .keyboardShortcut(.defaultAction)
                .disabled(history.preview == nil)
        }
        .padding(16)
    }
}

/// Content of a page without any way to edit it.
private struct PagePreview: View {
    let page: Page
    @Environment(WorkspaceModel.self) private var model

    var body: some View {
        let numbers = page.listNumbers
        LazyVStack(alignment: .leading, spacing: 8) {
            if let icon = page.icon { Text(verbatim: icon).font(.system(size: 40)) }
            Text(verbatim: displayTitle(page.title)).font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
            properties
            // Collapsed content is shown as well, since this is about what the version contains.
            ForEach(page.blocks) { block in
                row(block, number: numbers[block.id])
                    .padding(.leading, CGFloat(min(block.indent, 12)) * Theme.indent)
            }
        }
        .foregroundStyle(.theme(Theme.text))
        .textSelection(.enabled)
        // Links belong to the past state and are not followed from here.
        .environment(\.openURL, OpenURLAction { _ in .discarded })
    }

    @ViewBuilder
    private var properties: some View {
        if let database = page.database {
            note(L("Datenbank mit den Spalten: \(database.properties.map(\.name).joined(separator: ", ")). Einträge sind eigene Seiten und bleiben beim Wiederherstellen unverändert."))
        }
        if let database = model.databasePage(of: page)?.database {
            ForEach(database.properties) { property in
                let text = database.text(of: property, in: page, index: model.pageIndex)
                if !text.isEmpty { note("\(property.name): \(text)") }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 13)).foregroundStyle(.theme(Theme.secondaryText))
    }

    @ViewBuilder
    private func row(_ block: Block, number: Int?) -> some View {
        switch block.kind {
        case .paragraph: text(block, .body)
        case .heading1: text(block, .heading1)
        case .heading2: text(block, .heading2)
        case .heading3: text(block, .heading3)
        case .task: marked(block.checked == true ? "☑" : "☐") { text(block, block.checked == true ? .completedTask : .body) }
        case .bulleted: marked("•") { text(block, .body) }
        case .numbered: marked("\(number ?? 1).") { text(block, .body) }
        case .toggle: marked("▸") { text(block, .body) }
        case .quote: marked("❝") { text(block, .quote) }
        case .callout: marked(block.icon ?? "💡") { text(block, .body) }
        case .code:
            text(block, .code).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.theme(Theme.codeBackground), in: .rect(cornerRadius: 4))
        case .table:
            if let table = block.table {
                Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(Array(table.rows.enumerated()), id: \.offset) { _, cells in
                        GridRow {
                            ForEach(cells) { cell in
                                rendered(cell.content, .tableCell)
                                    .padding(6)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                    .border(.theme(Theme.line))
                            }
                        }
                    }
                }
            }
        case .divider: Divider()
        case .image: Label(block.text.isEmpty ? L("Bild") : block.text, systemImage: "photo")
        case .file: Label(displayTitle(block.text), systemImage: "paperclip")
        case .page: Label(displayTitle(block.pageID.flatMap(model.page)?.title ?? ""), systemImage: "doc.text")
        }
    }

    private func marked(_ marker: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: marker).font(.system(size: 15)).frame(minWidth: 18)
            content()
        }
    }

    private func text(_ block: Block, _ style: BlockTextStyle) -> some View {
        rendered(block.content, style, color: block.color, language: block.language.flatMap(CodeLanguage.init(tag:)))
    }

    private func rendered(_ content: RichText, _ style: BlockTextStyle, color: BlockColor? = nil, language: CodeLanguage? = nil) -> some View {
        Text(AttributedString(TextRenderer(style: style, color: color, language: language).render(content)))
            .fixedSize(horizontal: false, vertical: true)
    }
}
