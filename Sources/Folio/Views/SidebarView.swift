import FolioCore
import SwiftUI

struct SidebarView: View {
    @Environment(WorkspaceModel.self) private var model
    @State private var isTrashPresented = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "folder.fill").font(.system(size: 13)).foregroundStyle(.theme(Theme.secondaryText)).accessibilityHidden(true)
                Text(verbatim: model.workspaceName).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                SidebarToggle()
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)

            VStack(spacing: 1) {
                action(L("Suchen"), "magnifyingglass", "⌘K") { model.isSearchPresented = true }
                action(L("Neue Seite"), "square.and.pencil", "⌘N") { Task { await model.createPage() } }
            }
            .padding(.horizontal, 6)

            ScrollView { pages.padding(.horizontal, 6).padding(.vertical, 12) }

            if let warning = model.workspaceWarning {
                Label(warning, systemImage: "exclamationmark.triangle").font(.callout).padding(12)
            }
            action(L("Papierkorb"), "trash", model.trash.isEmpty ? "" : String(model.trash.count)) { isTrashPresented = true }
                .popover(isPresented: $isTrashPresented, arrowEdge: .trailing) { TrashView { isTrashPresented = false } }
                .padding(6)
        }
        .foregroundStyle(.theme(Theme.text))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.theme(Theme.sidebar))
    }

    private var pages: some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            if !model.tree.favorites.isEmpty {
                header(L("Favoriten"))
                ForEach(model.tree.favorites, id: \.favoriteID) { PageRow(node: $0, level: 0, isMovable: false) }
                Color.clear.frame(height: 14)
            }
            HStack {
                header(L("Seiten"))
                Spacer()
                Menu {
                    Button(L("Neue Seite"), systemImage: "doc.text") { Task { await model.createPage() } }
                    Button(L("Neue Datenbank"), systemImage: "tablecells") { Task { await model.createDatabase() } }
                    if !model.tree.templates.isEmpty {
                        Menu(L("Neue Seite aus Vorlage"), systemImage: "doc.on.doc") {
                            ForEach(model.tree.templates) { template in
                                Button(displayTitle(template.title)) { Task { await model.createPage(fromTemplate: template.id) } }
                            }
                        }
                        .disabled(model.isDuplicating)
                    }
                    Divider()
                    Button(L("Importieren …"), systemImage: "square.and.arrow.down") { Panels.chooseImport(for: model) }
                } label: {
                    Image(systemName: "plus").font(.system(size: 12)).frame(width: 16, height: 16)
                }
                .menuStyle(.button).buttonStyle(HoverButtonStyle(padding: 3)).menuIndicator(.hidden).fixedSize()
                .help(L("Seite oder Datenbank anlegen"))
                .accessibilityLabel(L("Seite oder Datenbank anlegen"))
                .padding(.trailing, 4)
            }
            ForEach(model.tree.roots) { PageRow(node: $0, level: 0) }
            section(L("Vorlagen"), model.tree.templates)
            section(L("Elternseite fehlt"), model.tree.orphans)
            section(L("Zyklische Zuordnung"), model.tree.cyclic)
            if !model.problems.isEmpty {
                header(L("Nicht lesbare Dateien")).padding(.top, 14)
                ForEach(model.problems) { ProblemRow(problem: $0) }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ nodes: [PageNode]) -> some View {
        if !nodes.isEmpty {
            header(title).padding(.top, 14)
            ForEach(nodes) { PageRow(node: $0, level: 0) }
        }
    }

    private func header(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.theme(Theme.secondaryText))
            .padding(.horizontal, 8)
            .frame(height: 24)
            .accessibilityAddTraits(.isHeader)
    }

    private func action(_ title: String, _ symbol: String, _ detail: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 13)).frame(width: 20).accessibilityHidden(true)
                Text(verbatim: title).font(.system(size: 14, weight: .medium))
                Spacer()
                Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(.theme(Theme.placeholder)).accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
        }
        .buttonStyle(HoverButtonStyle(padding: 0))
        .foregroundStyle(.theme(Theme.secondaryText))
    }
}

struct SidebarToggle: View {
    @Environment(WorkspaceModel.self) private var model

    var body: some View {
        Button { model.isSidebarVisible.toggle() } label: {
            Image(systemName: "sidebar.left").font(.system(size: 14)).frame(width: 20, height: 18)
        }
        .buttonStyle(HoverButtonStyle())
        .foregroundStyle(.theme(Theme.secondaryText))
        .help(L("Seitenleiste ein- oder ausblenden"))
        .accessibilityLabel(L("Seitenleiste ein- oder ausblenden"))
    }
}

private extension PageNode {
    /// A lazy stack shows only one of two rows with the same ID, and a favorite is also in the page tree.
    var favoriteID: String { "favorite-\(id)" }
}

/// Actions of a page, in the context menu and the top bar.
struct PageActions: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID

    var body: some View {
        if let page = model.page(pageID), !model.isInTrash(pageID) {
            Button(page.isFavorite ? L("Aus Favoriten entfernen") : L("Zu Favoriten hinzufügen"), systemImage: "star") {
                model.toggleFavorite(pageID)
            }
            Button(page.database == nil ? L("Neue Unterseite") : L("Neuer Eintrag"), systemImage: "plus") {
                Task { await model.createPage(parentID: pageID) }
            }
            if page.database == nil {
                Button(L("Neue Datenbank darunter"), systemImage: "tablecells") { Task { await model.createDatabase(parentID: pageID) } }
            }
            Button(L("Duplizieren"), systemImage: "plus.square.on.square") { Task { await model.duplicatePage(pageID) } }
                .disabled(model.isDuplicating)
            if page.isTemplate {
                Button(model.databasePage(of: page) == nil ? L("Neue Seite aus Vorlage") : L("Neuer Eintrag aus Vorlage"), systemImage: "doc.badge.plus") {
                    Task { await model.createPage(fromTemplate: pageID) }
                }
                .disabled(model.isDuplicating)
            }
            Button(page.isTemplate ? L("Nicht mehr als Vorlage verwenden") : L("Als Vorlage verwenden"), systemImage: "doc.on.doc") {
                model.setTemplate(!page.isTemplate, pageID)
            }
            Divider()
            Button(L("Nach oben"), systemImage: "arrow.up") { model.movePage(pageID, by: -1) }
            Button(L("Nach unten"), systemImage: "arrow.down") { model.movePage(pageID, by: 1) }
            if page.parentID != nil {
                Button(L("Auf oberste Ebene verschieben"), systemImage: "arrow.up.left") { model.movePage(pageID, .lastChild(of: nil)) }
            }
            Divider()
            Button(L("Versionsverlauf …"), systemImage: "clock.arrow.circlepath") { Task { await model.showVersions(of: pageID) } }
            Button(L("Als Markdown exportieren …"), systemImage: "square.and.arrow.up") { Panels.exportMarkdown(pageID, from: model) }
            if page.database != nil {
                Button(L("Als CSV exportieren …"), systemImage: "tablecells") { Panels.exportCSV(pageID, from: model) }
            }
            Button(L("In den Papierkorb"), systemImage: "trash") { model.moveToTrash(pageID) }
        }
    }
}

private struct PageRow: View {
    private enum DropZone { case before, into, after }

    @Environment(WorkspaceModel.self) private var model
    let node: PageNode
    let level: Int
    /// Favorites are flat and keep their place in the tree.
    var isMovable = true
    @State private var isHovering = false
    @State private var zone: DropZone?

    private var isExpanded: Bool { isMovable && model.expandedPages.contains(node.id) }

    var body: some View {
        VStack(spacing: 1) {
            row
            if isExpanded { ForEach(node.children) { PageRow(node: $0, level: level + 1) } }
        }
    }

    private var row: some View {
        HStack(spacing: 4) {
            disclosure
            Text(verbatim: displayTitle(node.title)).font(.system(size: 14)).lineLimit(1)
            Spacer(minLength: 0)
            if isHovering {
                Menu { PageActions(pageID: node.id) } label: { symbol("ellipsis") }
                    .menuStyle(.button).buttonStyle(HoverButtonStyle(padding: 2)).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(L("Seitenaktionen"))
                let label = node.isDatabase ? L("Neuer Eintrag") : L("Neue Unterseite")
                Button { Task { await model.createPage(parentID: node.id) } } label: { symbol("plus") }
                    .buttonStyle(HoverButtonStyle(padding: 2))
                    .help(label)
                    .accessibilityLabel(label)
            }
        }
        .padding(.leading, 6 + CGFloat(level) * 14)
        .padding(.trailing, 4)
        .frame(height: 28)
        .background(background, in: .rect(cornerRadius: 5))
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .onTapGesture { model.select(node.id) }
        .overlay(alignment: zone == .before ? .top : .bottom) {
            if zone == .before || zone == .after { Rectangle().fill(.theme(Theme.accent)).frame(height: 2) }
        }
        .contextMenu { PageActions(pageID: node.id) }
        .onDrag {
            model.dragged = .page(node.id)
            return NSItemProvider(object: displayTitle(node.title) as NSString)
        }
        .onDrop(of: [.plainText], delegate: Drop(model: model, target: node.id, isEnabled: isMovable, zone: $zone))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(displayTitle(node.title))
        .accessibilityAddTraits(model.selectedPageID == node.id ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.select(node.id) }
        // The buttons of the row only appear under the mouse pointer.
        .accessibilityActions { PageActions(pageID: node.id) }
    }

    private var background: Color {
        if zone == .into { return .theme(Theme.background(.blue)) }
        if model.selectedPageID == node.id { return .theme(Theme.selected) }
        return isHovering ? .theme(Theme.hover) : .clear
    }

    /// The icon turns into an arrow on hover if there are subpages.
    @ViewBuilder
    private var disclosure: some View {
        if isMovable, !node.children.isEmpty {
            Button {
                if isExpanded { model.expandedPages.remove(node.id) } else { model.expandedPages.insert(node.id) }
            } label: {
                if isHovering {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 20, height: 20)
                } else {
                    PageIcon(icon: node.icon, isDatabase: node.isDatabase)
                }
            }
            .buttonStyle(HoverButtonStyle(padding: 0))
            .accessibilityLabel(isExpanded ? L("Zuklappen") : L("Aufklappen"))
        } else {
            PageIcon(icon: node.icon, isDatabase: node.isDatabase)
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText)).frame(width: 16, height: 16)
    }

    private struct Drop: DropDelegate {
        let model: WorkspaceModel
        let target: UUID
        let isEnabled: Bool
        @Binding var zone: DropZone?

        func validateDrop(info: DropInfo) -> Bool {
            guard isEnabled, case .page(let id) = model.dragged else { return false }
            return id != target
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            zone = info.location.y < 7 ? .before : (info.location.y > 21 ? .after : .into)
            return DropProposal(operation: .move)
        }

        func dropExited(info: DropInfo) { zone = nil }

        func performDrop(info: DropInfo) -> Bool {
            let placement: PageTree.Placement = switch zone {
            case .before: .before(target)
            case .after: .after(target)
            case .into, nil: .lastChild(of: target)
            }
            zone = nil
            guard case .page(let id) = model.dragged else { return false }
            model.dragged = nil
            return model.movePage(id, placement)
        }
    }
}

private struct ProblemRow: View {
    @Environment(WorkspaceModel.self) private var model
    let problem: PageProblem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(problem.fileName, systemImage: problem.reason == .notDownloaded ? "icloud.and.arrow.down" : "exclamationmark.triangle")
                .lineLimit(1)
                .truncationMode(.middle)
            Text(verbatim: describe(problem.reason)).font(.caption).foregroundStyle(.theme(Theme.secondaryText))
            if problem.reason == .notDownloaded {
                Button(L("Laden")) { Task { await model.requestDownload(problem) } }.controlSize(.small)
            }
        }
        .padding(8)
        .help(problem.fileName)
    }
}

private struct TrashView: View {
    @Environment(WorkspaceModel.self) private var model
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: L("Papierkorb")).font(.headline)
            if model.trash.isEmpty {
                Text(verbatim: L("Der Papierkorb ist leer."))
                    .foregroundStyle(.theme(Theme.secondaryText))
                    .frame(maxWidth: .infinity, minHeight: 100)
            } else {
                ScrollView {
                    VStack(spacing: 2) { ForEach(model.trash) { row($0) } }
                }
                .frame(maxHeight: 320)
                Text(verbatim: L("Folio leert den Papierkorb nie von selbst."))
                    .font(.caption)
                    .foregroundStyle(.theme(Theme.secondaryText))
            }
        }
        .padding(14)
        .frame(width: 340)
    }

    private func row(_ page: Page) -> some View {
        HStack(spacing: 6) {
            Button {
                close()
                model.select(page.id)
            } label: {
                HStack(spacing: 6) {
                    PageIcon(icon: page.icon, isDatabase: page.database != nil)
                    Text(verbatim: displayTitle(page.title)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(HoverButtonStyle())
            Button { model.restore(page.id) } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(HoverButtonStyle())
                .help(L("Wiederherstellen"))
                .accessibilityLabel(L("Wiederherstellen"))
            DeleteButton(pageID: page.id, isCompact: true)
        }
    }
}

/// Permanent deletion, always with confirmation.
struct DeleteButton: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    var isCompact = false
    @State private var isAsking = false

    var body: some View {
        Group {
            if isCompact {
                Button { isAsking = true } label: { Image(systemName: "trash") }.buttonStyle(HoverButtonStyle())
            } else {
                Button(L("Endgültig löschen …")) { isAsking = true }
            }
        }
        .help(L("Endgültig löschen …"))
        .accessibilityLabel(L("Endgültig löschen …"))
        .confirmationDialog(L("Seite endgültig löschen?"), isPresented: $isAsking) {
            Button(L("Endgültig löschen"), role: .destructive) { Task { await model.deletePermanently(pageID) } }
            Button(L("Abbrechen"), role: .cancel) {}
        } message: {
            let count = model.subpageCount(of: pageID)
            Text(verbatim: (count > 0 ? L("Dazu gehörende Unterseiten: \(String(count)).") + " " : "")
                + L("Eine Sicherung bleibt nur auf diesem Mac. Bilder und Dateien bleiben im Ordner Assets."))
        }
    }
}
