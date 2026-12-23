import FolioCore
import SwiftUI

struct SearchView: View {
    @Environment(WorkspaceModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits: [SearchHit] = []
    @State private var selection = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(L("Titel und Texte durchsuchen"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isFocused)
                    .accessibilityLabel(L("Titel und Texte durchsuchen"))
                    .onSubmit { open(selection) }
                    .onKeyPress(.downArrow) { move(1) }
                    .onKeyPress(.upArrow) { move(-1) }
            }
            .padding(16)
            Divider()
            if hits.isEmpty {
                Text(verbatim: query.isEmpty ? L("Gib einen Suchbegriff ein.") : L("Keine Treffer"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                results
            }
        }
        .frame(width: 560, height: 400)
        .background(.theme(Theme.popup))
        .announcesChoice(hits.indices.contains(selection) ? displayTitle(hits[selection].title) : nil, selection, of: hits.count)
        .onAppear { isFocused = true }
        .onChange(of: query) {
            hits = model.search(query)
            selection = 0
        }
        .onExitCommand { dismiss() }
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                        Button { open(index) } label: { row(hit, isSelected: index == selection) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(index == selection ? .isSelected : [])
                    }
                }
                .padding(8)
            }
            .onChange(of: selection) {
                if hits.indices.contains(selection) { proxy.scrollTo(hits[selection].id) }
            }
        }
    }

    private func row(_ hit: SearchHit, isSelected: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            PageIcon(icon: model.page(hit.pageID)?.icon, isDatabase: model.page(hit.pageID)?.database != nil)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: displayTitle(hit.title)).lineLimit(1)
                if let snippet = hit.snippet {
                    Text(verbatim: snippet).font(.callout).foregroundStyle(.theme(Theme.secondaryText)).lineLimit(2)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.theme(Theme.text))
        .background(isSelected ? .theme(Theme.selected) : Color.clear, in: .rect(cornerRadius: 6))
        .contentShape(.rect)
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard !hits.isEmpty else { return .ignored }
        selection = min(max(selection + step, 0), hits.count - 1)
        return .handled
    }

    private func open(_ index: Int) {
        guard hits.indices.contains(index) else { return }
        model.select(hits[index].pageID)
        dismiss()
    }
}
