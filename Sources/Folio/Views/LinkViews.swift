import FolioCore
import SwiftUI

/// Seitenauswahl nach @ oder [[.
struct MentionMenuView: View {
    static let width: CGFloat = 320
    private static let rowHeight: CGFloat = 32
    static func height(for menu: MentionMenu) -> CGFloat { CGFloat(menu.options.count) * rowHeight + 12 }

    @Environment(WorkspaceModel.self) private var model
    let menu: MentionMenu
    let onChoose: (MentionOption) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(menu.options.enumerated()), id: \.element) { index, option in
                Button { onChoose(option) } label: { label(option) }
                    .buttonStyle(HoverButtonStyle(isSelected: index == menu.selection, padding: 0))
                    .focusable(false)
                    .accessibilityAddTraits(index == menu.selection ? .isSelected : [])
            }
        }
        .padding(6)
        .frame(width: Self.width, height: Self.height(for: menu))
        .popupSurface()
        .announcesChoice(menu.options.indices.contains(menu.selection) ? name(menu.options[menu.selection]) : nil, menu.selection, of: menu.options.count)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Seite verlinken"))
    }

    private func name(_ option: MentionOption) -> String {
        switch option {
        case .page(let id): displayTitle(model.page(id)?.title ?? "")
        case .create(let title): L("Seite „\(title)“ anlegen")
        }
    }

    private func label(_ option: MentionOption) -> some View {
        HStack(spacing: 8) {
            switch option {
            case .page(let id):
                let page = model.page(id)
                PageIcon(icon: page?.icon, isDatabase: page?.database != nil, size: 15).frame(width: 20)
                Text(verbatim: displayTitle(page?.title ?? "")).lineLimit(1)
                Spacer(minLength: 8)
                if let parent = page?.parentID.flatMap(model.page) {
                    Text(verbatim: displayTitle(parent.title)).font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText)).lineLimit(1)
                }
            case .create(let title):
                Image(systemName: "plus").frame(width: 20).accessibilityHidden(true)
                Text(verbatim: L("Seite „\(title)“ anlegen")).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(.theme(Theme.text))
        .padding(.horizontal, 6)
        .frame(height: Self.rowHeight)
    }
}

/// Zahl der Rückverweise unter dem Titel, aufklappbar.
struct BacklinksView: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    @State private var isExpanded = false

    var body: some View {
        let count = model.linkSources[pageID]?.count ?? 0
        if count > 0 {
            VStack(alignment: .leading, spacing: 0) {
                Button { isExpanded.toggle() } label: {
                    Label(count == 1 ? L("1 Rückverweis") : L("\(String(count)) Rückverweise"), systemImage: "arrow.down.left")
                        .font(.system(size: 13))
                }
                .buttonStyle(HoverButtonStyle())
                .foregroundStyle(.theme(Theme.secondaryText))
                .accessibilityValue(isExpanded ? L("Aufgeklappt") : L("Zugeklappt"))
                if isExpanded {
                    let items = model.backlinks(of: pageID)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) { ForEach(items, content: row) }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(CGFloat(items.count) * 32, 192))
                }
            }
            .padding(.bottom, 10)
        }
    }

    private func row(_ item: WorkspaceModel.BacklinkItem) -> some View {
        Button { model.select(item.id) } label: {
            HStack(spacing: 8) {
                PageIcon(icon: item.page.icon, isDatabase: item.page.database != nil, size: 14).frame(width: 18)
                Text(verbatim: displayTitle(item.page.title)).font(.system(size: 14, weight: .medium)).lineLimit(1).layoutPriority(1)
                if let snippet = item.snippet ?? model.databasePage(of: item.page).map({ L("Eintrag in „\(displayTitle($0.title))“") }) {
                    Text(verbatim: snippet).font(.system(size: 13)).foregroundStyle(.theme(Theme.secondaryText)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: 32)
        }
        .buttonStyle(HoverButtonStyle(padding: 0))
    }
}
